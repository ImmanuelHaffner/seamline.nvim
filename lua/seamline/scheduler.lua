-- Turns events and timers into invalidations of cache entries, rate-limited per key, runs async providers, coalesces
-- the redraws they request, and drops the entries of closed windows, wiped buffers and closed tabs.

local cache = require 'seamline.cache'
local clock = require 'seamline.clock'
local context = require 'seamline.context'
local debug = require 'seamline.debug'
local errors = require 'seamline.errors'

local M = {}

local function set(list)
    local s = {}
    for _, v in ipairs(list) do
        s[v] = true
    end
    return s
end

-- Events that concern `args.buf`; for any other event Neovim sets it to the current buffer, whatever changed.
local BUF_EVENTS = set {
    'BufAdd',
    'BufDelete',
    'BufEnter',
    'BufFilePost',
    'BufLeave',
    'BufModifiedSet',
    'BufNewFile',
    'BufReadPost',
    'BufWinEnter',
    'BufWinLeave',
    'BufWritePost',
    'FileChangedShellPost',
    'FileType',
    'InsertEnter',
    'InsertLeave',
    'TextChanged',
    'TextChangedI',
    'TextChangedP',
    'DiagnosticChanged',
    'LspAttach',
    'LspDetach',
}
local CURSOR_EVENTS = set { 'CursorMoved', 'CursorMovedI' }

local segments = {} ---@type table<string, seamline.Segment>
local redraw_pending, redraw_all = false, false
local epoch = 0

-- Rate-limit state per segment and target key; invalidations of every entry share the bucket `ALL`.
local ALL = {}
---@type table<string, table<any, { timer: seamline.Timer, pending?: boolean }>>
local limits = {}

-- One timer per distinct `every` interval, with the segments whose every entry it invalidates and, for a
-- function `every`, the single entries it does.
---@type table<integer, { timer: seamline.Timer, all: table<string, true>, keys: table<string, table<any, true>> }>
local intervals = {}
-- The interval a function `every` last gave each entry, by segment and key.
local entry_intervals = {} ---@type table<string, table<any, integer>>

---The run state of an async entry. Whether it is fresh, stale or empty is the entry's own `stale` and `has_value`.
---@class seamline.Run
---@field state 'idle'|'running'|'backoff'|'failed'
---@field invalidations integer invalidations since the current run started
---@field handle? { kill: fun(self: any, signal: integer) }|fun() what the provider returned, to cancel it
---@field token? table identifies the run in flight; a `done` of any other is ignored
---@field timer? seamline.Timer the run's timeout
---@field scheduled? boolean a draw scheduled a start that has not happened yet
---@field attempt integer

-- Runs in flight, so teardown can cancel them.
local inflight = {} ---@type table<seamline.Run, true>
-- Display records: the async entries each drawn statusline displays, per window or `0` under laststatus=3.
local records = {} ---@type table<integer, seamline.Entry[]>

local function redraw_for(segment, key)
    M.request_redraw(not (segment.scope == 'win' and not segment.key and key == vim.api.nvim_get_current_win()))
end

---Requests a redraw of the statusline in the next tick, coalescing every request of this one. `all` asks for every
---window's statusline, not only the current one's.
---@param all boolean
function M.request_redraw(all)
    redraw_all = redraw_all or all
    if redraw_pending then
        return
    end
    redraw_pending = true
    local scheduled_in = epoch
    vim.schedule(function()
        if scheduled_in ~= epoch then
            return
        end
        local bang = redraw_all and vim.o.laststatus ~= 3
        redraw_pending, redraw_all = false, false
        vim.cmd(bang and 'redrawstatus!' or 'redrawstatus')
    end)
end

local function run_of(entry)
    local run = entry.run
    if not run then
        run = { state = 'idle', invalidations = 0, attempt = 0 }
        entry.run = run
    end
    return run
end

local function is_displayed(entry)
    return entry.shown ~= nil and next(entry.shown) ~= nil
end

---Whether `entry` is still the cache's entry under its key, rather than one dropped since.
local function is_current(entry)
    return cache.entries(entry.segment)[entry.key] == entry
end

---Ends the run in flight without cancelling it.
local function finish(run)
    if run.timer then
        run.timer:close()
    end
    run.token, run.timer, run.handle = nil, nil, nil
    inflight[run] = nil
end

---Ends the run in flight and cancels it through its handle.
local function cancel(run)
    local handle = run.handle
    finish(run)
    if type(handle) == 'function' then
        pcall(handle)
    elseif type(handle) == 'table' and type(handle.kill) == 'function' then
        pcall(handle.kill, handle, 15)
    end
end

---The scope context a run of `entry` receives, built from live editor state. A keyed entry takes it from a
---statusline that displays it, the one in `preferred` first, and only from one whose context still derives the
---entry's key, since a context deriving another key describes another entry's inputs. nil: none does.
local function run_ctx(segment, entry, preferred)
    if not segment.key then
        return context.live_scope_ctx(segment.scope, entry.key)
    end
    local candidates = { preferred }
    for _, scope_key in pairs(entry.shown or {}) do
        candidates[#candidates + 1] = scope_key
    end
    for _, scope_key in pairs(candidates) do
        local ctx = context.live_scope_ctx(segment.scope, scope_key)
        if ctx then
            local ok, key = pcall(segment.key, ctx)
            if ok and key == entry.key then
                return ctx
            end
        end
    end
end

local start

---After a run of `entry` ended: an invalidation during it means its inputs changed, so the next run starts at once
---with a full set of attempts if the entry is displayed, or waits for the draw that displays it.
---@return boolean invalidated
local function after_run(segment, entry, run)
    if run.invalidations == 0 then
        return false
    end
    entry.stale = true
    run.state, run.attempt = 'idle', 0
    if is_displayed(entry) then
        start(segment, entry)
    end
    return true
end

---A failed run is retried after a doubling delay while attempts remain; then the entry gives up, which is the one
---failure that notifies. An invalidation during the failing run starts over instead.
local function failed(segment, entry, run, err)
    finish(run)
    local source = 'segment ' .. segment.name
    if after_run(segment, entry, run) then
        errors.store(source, err)
        return
    end
    run.attempt = run.attempt + 1
    if run.attempt > segment.retries then
        run.state, run.attempt = 'failed', 0
        errors.report(source, err)
        return
    end
    errors.store(source, err)
    run.state = 'backoff'
    -- Counted as in flight, so teardown and drops close the delay.
    inflight[run] = true
    local delay = segment.retry_delay * 2 ^ (run.attempt - 1)
    local timer = clock.timer()
    run.timer = timer
    timer:start(delay, 0, function()
        if run.timer ~= timer or not is_current(entry) then
            return
        end
        finish(run)
        run.state = 'idle'
        if not (is_displayed(entry) and start(segment, entry)) then
            run.attempt = 0
        end
    end)
end

local function delivered(segment, entry, run, value, ctx)
    finish(run)
    local ok, err = M.store(segment, entry, value, ctx)
    if not ok then
        failed(segment, entry, run, err)
        return
    end
    redraw_for(segment, entry.key)
    run.state, run.attempt = 'idle', 0
    after_run(segment, entry, run)
end

---Starts a run of `entry` unless one is in flight, with the scope context built now. Never call it from a draw.
---@param preferred? any the scope key of the statusline that asked for the run
---@return boolean started false: a run is in flight, or no statusline that displays the entry can give it a context
start = function(segment, entry, preferred)
    local run = run_of(entry)
    if run.state == 'running' or run.state == 'backoff' then
        return false
    end
    local ctx = run_ctx(segment, entry, preferred)
    if not ctx then
        run.state = 'idle'
        return false
    end
    local token, started_in = {}, epoch
    run.state, run.invalidations, run.token = 'running', 0, token
    inflight[run] = true
    local function done(value, err)
        -- May be called from a fast-event context, where nothing but scheduling is safe.
        vim.schedule(function()
            if started_in ~= epoch or run.token ~= token or not is_current(entry) then
                return
            end
            if err ~= nil then
                failed(segment, entry, run, err)
            else
                delivered(segment, entry, run, value, ctx)
            end
        end)
    end
    run.timer = clock.timer()
    run.timer:start(segment.timeout, 0, function()
        if run.token == token then
            cancel(run)
            failed(segment, entry, run, ('timed out after %d ms'):format(segment.timeout))
        end
    end)
    local ok, handle = pcall(segment.provider, ctx, done)
    if run.token ~= token then
        return true
    end
    if ok then
        run.handle = handle
    else
        failed(segment, entry, run, handle)
    end
    return true
end

---Marks an async entry stale; a run in flight only learns that its result is outdated. Otherwise, after cutting a
---retry delay short with a full set of attempts, the entry starts a run at once if it is displayed.
local function invalidate_async(segment, entry)
    local run = run_of(entry)
    cache.mark_stale(entry, true)
    if run.state == 'running' then
        run.invalidations = run.invalidations + 1
        return
    end
    if run.state == 'backoff' then
        finish(run)
        run.attempt = 0
    end
    run.state = 'idle'
    if is_displayed(entry) then
        start(segment, entry)
    end
end

---Marks entries of segment `name` stale: the one under `key`, or every one without a key. A synchronous change
---requests a redraw; an async entry starts a run if it is displayed, which requests one when it stores its value.
---@param name string a configured segment
---@param key any
function M.invalidate(name, key)
    local segment = segments[name]
    if segment.async then
        if key == nil then
            for _, entry in pairs(cache.entries(name)) do
                invalidate_async(segment, entry)
            end
        elseif cache.entries(name)[key] then
            invalidate_async(segment, cache.entries(name)[key])
        end
        return
    end
    local changed = false
    local function mark(entry)
        if entry and not entry.stale then
            cache.mark_stale(entry)
            changed = true
        end
    end
    if key == nil then
        for _, entry in pairs(cache.entries(name)) do
            mark(entry)
        end
    else
        mark(cache.entries(name)[key])
    end
    if changed then
        redraw_for(segment, key)
    end
end

---Invalidates as `M.invalidate` does, subject to the segment's `debounce` or `throttle`, which keep their state per
---key, with invalidations of every entry in a bucket of their own.
---@param name string a configured segment
---@param key any
function M.request(name, key)
    local segment = segments[name]
    local ms = segment.debounce or segment.throttle
    if not ms then
        return M.invalidate(name, key)
    end
    local bucket = key == nil and ALL or key
    local by_key = limits[name] or {}
    limits[name] = by_key
    local state = by_key[bucket]
    local started_in = epoch
    local function done()
        state.timer:close()
        by_key[bucket] = nil
    end
    if segment.debounce then
        if not state then
            state = { timer = clock.timer() }
            by_key[bucket] = state
        end
        state.timer:start(ms, 0, function()
            if started_in == epoch then
                done()
                M.invalidate(name, key)
            end
        end)
        return
    end
    if state then
        state.pending = true
        return
    end
    state = { timer = clock.timer() }
    by_key[bucket] = state
    M.invalidate(name, key)
    -- A trailing invalidation opens a period of its own, so none is applied within `ms` of another.
    local function period_over()
        if started_in ~= epoch then
            return
        end
        if state.pending then
            state.pending = false
            M.invalidate(name, key)
            state.timer:start(ms, 0, period_over)
        else
            done()
        end
    end
    state.timer:start(ms, 0, period_over)
end

local function tick(iv)
    for name in pairs(iv.all) do
        M.request(name, nil)
    end
    for name, keys in pairs(iv.keys) do
        local by_key = cache.entries(name)
        for key in pairs(keys) do
            if by_key[key] then
                M.request(name, key)
            else
                -- Evicted from the cache since its interval was set.
                M.set_interval(name, key, nil)
            end
        end
    end
end

---The timer of interval `ms`, started on first use.
local function interval(ms)
    local iv = intervals[ms]
    if not iv then
        iv = { timer = clock.timer(), all = {}, keys = {} }
        intervals[ms] = iv
        iv.timer:start(ms, ms, function()
            if intervals[ms] == iv then
                tick(iv)
            end
        end)
    end
    return iv
end

---Sets the interval of one entry of segment `name`, `nil` for none; a timer nothing uses any more is closed.
---@param name string
---@param key any
---@param ms? integer
function M.set_interval(name, key, ms)
    local by_key = entry_intervals[name] or {}
    entry_intervals[name] = by_key
    local old = by_key[key]
    if old == ms then
        return
    end
    by_key[key] = ms
    if old then
        local iv = intervals[old]
        iv.keys[name][key] = nil
        if next(iv.keys[name]) == nil then
            iv.keys[name] = nil
        end
        if next(iv.all) == nil and next(iv.keys) == nil then
            iv.timer:close()
            intervals[old] = nil
        end
    end
    if ms then
        local iv = interval(ms)
        iv.keys[name] = iv.keys[name] or {}
        iv.keys[name][key] = true
    end
end

---Evaluates a function `every` on the value `entry` just stored, which sets the entry's interval.
local function every_after_store(segment, entry)
    local every = segment.every
    if type(every) ~= 'function' then
        return
    end
    local ok, ms = pcall(every, entry.value)
    if not ok or not (ms == nil or type(ms) == 'number' and ms > 0 and ms % 1 == 0) then
        errors.report('segment ' .. segment.name, ok and 'every must return a positive integer or nil' or ms)
        ms = nil
    end
    M.set_interval(segment.name, entry.key, ms)
end

---Stores a provider's value in `entry`, with the segment's base style evaluated from it, and evaluates a function
---`every`. Fails, storing nothing, when an `hl` function fails.
---@param segment seamline.Segment
---@param entry seamline.Entry
---@param value any
---@param ctx table the scope context the value was computed in
---@return boolean ok
---@return any err
function M.store(segment, entry, value, ctx)
    local style = segment.hl
    if type(style) == 'function' then
        local ok, result = pcall(style, value, ctx)
        if not ok or (result ~= nil and type(result) ~= 'table') then
            return false, ok and 'hl must return a style table' or result
        end
        style = result
    end
    cache.store(entry, value, style)
    every_after_store(segment, entry)
    return true
end

---Schedules a start of `entry`'s run outside the draw that found it stale or empty.
local function schedule_start(segment, entry, run, scope_key)
    run.scheduled = true
    local scheduled_in = epoch
    vim.schedule(function()
        run.scheduled = false
        if scheduled_in == epoch and is_current(entry) and (entry.stale or not entry.has_value) then
            start(segment, entry, scope_key)
        end
    end)
end

---Records what a draw of the statusline `record_key` displays, and schedules a run for each async entry it finds
---stale or empty with no run in flight. `replace` replaces the statusline's record, which a memo hit leaves as it is.
---@param record_key integer the window, or `0` under laststatus=3
---@param entries (seamline.Entry|false)[]
---@param d seamline.DrawCtx
---@param replace boolean
function M.display(record_key, entries, d, replace)
    local new
    for _, entry in ipairs(entries) do
        local segment = entry and segments[entry.segment]
        if segment and segment.async then
            ---@cast entry seamline.Entry
            local scope_key = context.scope_key(segment.scope, d)
            local run = run_of(entry)
            if run.state == 'idle' and (entry.stale or not entry.has_value) and not run.scheduled then
                schedule_start(segment, entry, run, scope_key)
            end
            if replace then
                new = new or {}
                new[#new + 1] = entry
                entry.shown = entry.shown or {}
                -- Set after the old record is cleared below; remember the key meanwhile.
                new[entry] = scope_key
            end
        end
    end
    if not replace then
        return
    end
    local old = records[record_key]
    if old then
        for _, entry in ipairs(old) do
            entry.shown[record_key] = nil
        end
    end
    if new then
        for _, entry in ipairs(new) do
            entry.shown[record_key] = new[entry]
        end
    end
    records[record_key] = new
end

---Forgets the display record of a statusline that no longer exists.
---@param record_key integer
function M.forget(record_key)
    for _, entry in ipairs(records[record_key] or {}) do
        entry.shown[record_key] = nil
    end
    records[record_key] = nil
end

---The key an event invalidates by default, or `nil` for every entry.
local function default_target(segment, event, args)
    if segment.key then
        return nil
    end
    if BUF_EVENTS[event] and segment.scope == 'buf' then
        return args.buf
    end
    if CURSOR_EVENTS[event] then
        if segment.scope == 'win' then
            return vim.api.nvim_get_current_win()
        elseif segment.scope == 'buf' then
            return args.buf
        end
    end
    return nil
end

local function drop_where(scope, gone)
    for name, segment in pairs(segments) do
        if segment.scope == scope and not segment.key then
            for key in pairs(cache.entries(name)) do
                if gone(key) then
                    cache.drop(name, key)
                    M.set_interval(name, key, nil)
                end
            end
        end
    end
end

---Creates an autocmd in `group` for every trigger of every segment, and those that drop entries, and starts the
---timers of every `every` interval.
---@param config seamline.Config
---@param group integer
function M.setup(config, group)
    segments = config.segments
    cache.set_on_drop(function(entry)
        local run = entry.run
        if run and inflight[run] then
            -- Eviction happens during a draw, where cancelling a process is not safe.
            vim.schedule(function()
                cancel(run)
            end)
        end
    end)
    for name, segment in pairs(segments) do
        if type(segment.every) == 'number' then
            interval(segment.every).all[name] = true
        end
        for _, trigger in ipairs(segment.on) do
            vim.api.nvim_create_autocmd(trigger.event, {
                group = group,
                pattern = trigger.pattern,
                desc = 'seamline: invalidate ' .. name,
                callback = function(args)
                    local key
                    if trigger.target then
                        local ok, result = pcall(trigger.target, args)
                        if ok then
                            key = result
                        else
                            errors.report('segment ' .. name, result)
                        end
                    else
                        key = default_target(segment, trigger.event, args)
                    end
                    M.request(name, key)
                end,
            })
        end
    end
    vim.api.nvim_create_autocmd('WinClosed', {
        group = group,
        desc = 'seamline: drop the entries of a closed window',
        callback = function(args)
            local win = assert(tonumber(args.match))
            drop_where('win', function(key)
                return key == win
            end)
            debug.record(win, nil)
            M.forget(win)
        end,
    })
    vim.api.nvim_create_autocmd('BufWipeout', {
        group = group,
        desc = 'seamline: drop the entries of a wiped buffer',
        callback = function(args)
            drop_where('buf', function(key)
                return key == args.buf
            end)
        end,
    })
    vim.api.nvim_create_autocmd('TabClosed', {
        group = group,
        desc = 'seamline: drop the entries of a closed tab',
        callback = function()
            drop_where('tab', function(key)
                return not vim.api.nvim_tabpage_is_valid(key)
            end)
        end,
    })
end

---Forgets the configuration, stops every timer and cancels every run in flight; a redraw or invalidation scheduled
---before is dropped.
function M.reset()
    for run in pairs(inflight) do
        cancel(run)
    end
    for _, by_key in pairs(limits) do
        for _, state in pairs(by_key) do
            state.timer:close()
        end
    end
    for _, iv in pairs(intervals) do
        iv.timer:close()
    end
    segments, limits, intervals, entry_intervals, inflight, records = {}, {}, {}, {}, {}, {}
    cache.set_on_drop(nil)
    redraw_pending, redraw_all = false, false
    epoch = epoch + 1
end

return M
