-- Turns events and timers into invalidations of cache entries, rate-limited per key, coalesces the redraws they
-- request, and drops the entries of closed windows, wiped buffers and closed tabs.

local cache = require 'seamline.cache'
local clock = require 'seamline.clock'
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

---Marks entries of segment `name` stale: the one under `key`, or every one without a key. A synchronous change
---requests a redraw; an async one waits for its run.
---@param name string a configured segment
---@param key any
function M.invalidate(name, key)
    local segment = segments[name]
    local changed = false
    local function mark(entry)
        if entry and not entry.stale then
            cache.mark_stale(entry, segment.async)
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
    if changed and not segment.async then
        local current_win = segment.scope == 'win' and key == vim.api.nvim_get_current_win()
        M.request_redraw(not current_win)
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

---Called whenever `entry` stores a value: evaluates a function `every` on it, which sets the entry's interval.
---@param segment seamline.Segment
---@param entry seamline.Entry
function M.stored(segment, entry)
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

---Forgets the configuration and stops every timer; a redraw or invalidation scheduled before is dropped.
function M.reset()
    for _, by_key in pairs(limits) do
        for _, state in pairs(by_key) do
            state.timer:close()
        end
    end
    for _, iv in pairs(intervals) do
        iv.timer:close()
    end
    segments, limits, intervals, entry_intervals = {}, {}, {}, {}
    redraw_pending, redraw_all = false, false
    epoch = epoch + 1
end

return M
