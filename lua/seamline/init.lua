---Configuration passed to `setup`; `seamline.spec` documents and validates its fields.
---@alias seamline.Opts table<string, any>

local cache = require 'seamline.cache'
local click = require 'seamline.click'
local compose = require 'seamline.compose'
local context = require 'seamline.context'
local debug = require 'seamline.debug'
local errors = require 'seamline.errors'
local hl = require 'seamline.hl'
local render = require 'seamline.render'
local scheduler = require 'seamline.scheduler'
local spec = require 'seamline.spec'

local M = {}

---The running configuration; `nil` until a `setup` succeeds.
---@type seamline.Config?
local config
---Errors of the latest `setup` that was rejected, for `:checkhealth seamline`.
---@type string[]
local rejected = {}
---The latest string drawn per window; the groups they name are live and must survive a collection.
---@type table<integer, string>
local drawn = {}

---The last full draw of a statusline and what it depended on; a draw that finds all of it unchanged returns `str`,
---and one that finds only slots changed re-renders them into `pieces`.
---@class seamline.Memo
---@field line integer index of the line drawn
---@field active boolean
---@field budget integer
---@field entries (seamline.Entry|false)[] the entries the line resolved to, compared by identity
---@field versions integer[] their versions after the draw
---@field str string
---@field spans seamline.Spans
---@field pieces string[] `str` split so each slot layout kept is a piece of its own
---@field slot_of table<integer, seamline.SlotState> the line's slots by entry index
---@field always integer[] entry indices of volatile slots, re-rendered on every draw

---One memo per drawn statusline: per window, or a single one, `0`, under `laststatus=3`.
---@type table<integer, seamline.Memo>
local memos = {}
local collection_scheduled = false
---Advanced by every teardown, so a callback scheduled for an earlier configuration does nothing.
local epoch = 0

local function collect()
    collection_scheduled = false
    local live = {}
    local function mark(str)
        for name in str:gmatch '%%#(Seamline%d+)#' do
            live[name] = true
        end
    end
    for win, str in pairs(drawn) do
        if vim.api.nvim_win_is_valid(win) then
            mark(str)
        else
            drawn[win] = nil
        end
    end
    for _, memo in pairs(memos) do
        mark(memo.str)
    end
    hl.collect(live)
end

---Schedules a collection of unused highlight groups, outside the draw, once the pool is over its limit.
local function schedule_collection()
    if hl.over_limit() and not collection_scheduled then
        collection_scheduled = true
        local scheduled_in = epoch
        vim.schedule(function()
            if scheduled_in == epoch then
                collect()
            end
        end)
    end
end

---How `memo` serves a draw of line `i` with these resolved entries: `'hit'` as it stands, `'splice'` with the slots
---at the returned entry indices re-rendered, or nil when the line must be drawn in full.
---@return 'hit'|'splice'|nil
---@return integer[]? changed
local function match(memo, i, d, resolved)
    if not (memo and memo.line == i and memo.active == d.active and memo.budget == d.budget) then
        return nil
    end
    local entries = resolved.entries
    if #entries ~= #memo.entries then
        return nil
    end
    local changed
    for k, entry in ipairs(entries) do
        if entry ~= memo.entries[k] then
            return nil
        end
        if entry and entry.version ~= memo.versions[k] then
            if not memo.slot_of[k] then
                return nil
            end
            changed = changed or {}
            changed[#changed + 1] = k
        end
    end
    for _, k in ipairs(memo.always) do
        if not (changed and vim.list_contains(changed, k)) then
            changed = changed or {}
            changed[#changed + 1] = k
        end
    end
    return changed and 'splice' or 'hit', changed
end

local COLOR_FIELDS = { 'bg_left', 'bg_right', 'fg_left', 'fg_right' }

---Re-renders the changed slots of `memo` into its string. Fails, changing nothing, when a slot appears, disappears
---or changes a colour at its edges, since that changes the transitions around it.
---@return boolean spliced
local function splice(memo, line, segments, resolved, changed)
    local replaced = {}
    for _, k in ipairs(changed) do
        local state = memo.slot_of[k]
        local ok, r = pcall(compose.slot, line, segments, resolved, k)
        if not (ok and r) or r.visible ~= state.visible then
            return false
        end
        if r.visible then
            for _, f in ipairs(COLOR_FIELDS) do
                if r.colors[f] ~= state.colors[f] then
                    return false
                end
            end
            if state.piece then
                replaced[state.piece] = r.str
            end
        end
    end
    for piece, str in pairs(replaced) do
        memo.pieces[piece] = str
    end
    for _, k in ipairs(changed) do
        local entry = resolved.entries[k]
        memo.versions[k] = entry and entry.version or 0
    end
    memo.str = table.concat(memo.pieces)
    return true
end

local STATUSLINE = "%!v:lua.require'seamline'.draw()"

---`g:qf_disable_statusline` as it was before `override_local` set it; nil while seamline has not set it.
---@type { value: any }?
local qf_before

---Clears the window-local `statusline` of every window showing `buf`, or of every window, unless it is seamline's,
---so the global value draws them.
local function take_over(buf)
    local wins = buf and vim.fn.win_findbuf(buf) or vim.api.nvim_list_wins()
    for _, win in ipairs(wins) do
        local value = vim.api.nvim_get_option_value('statusline', { scope = 'local', win = win })
        if value ~= '' and value ~= STATUSLINE then
            vim.api.nvim_set_option_value('statusline', '', { scope = 'local', win = win })
        end
    end
end

---Removes everything the previous `setup` created: its autocmds, its cached values, memos and stored strings, its
---errors and debug spans, pending redraws, every highlight group it defined, and `g:qf_disable_statusline` if it set
---it.
function M._teardown()
    epoch = epoch + 1
    pcall(vim.api.nvim_del_augroup_by_name, 'Seamline')
    scheduler.reset()
    cache.reset()
    render.reset()
    debug.reset()
    errors.reset()
    hl.reset()
    click.reset()
    drawn, memos, collection_scheduled = {}, {}, false
    if qf_before then
        vim.g.qf_disable_statusline = qf_before.value
        qf_before = nil
    end
end

---Configures seamline and installs it as the global statusline. Every call tears down what the previous one
---created and builds afresh; an invalid configuration is reported, and the previous one keeps running.
---@param opts? seamline.Opts
function M.setup(opts)
    local normalized, errs = spec.normalize(opts)
    if not normalized then
        rejected = errs
        vim.notify('seamline: invalid configuration\n' .. table.concat(errs, '\n'), vim.log.levels.ERROR)
        return
    end
    M._teardown()
    config, rejected = normalized, {}
    local group = vim.api.nvim_create_augroup('Seamline', { clear = true })
    vim.api.nvim_create_autocmd('ColorScheme', {
        group = group,
        callback = function()
            hl.on_colorscheme()
            -- Memoised strings name groups whose colours were resolved from the old scheme.
            memos = {}
            vim.cmd 'redrawstatus!'
        end,
    })
    vim.api.nvim_create_autocmd('WinClosed', {
        group = group,
        desc = 'seamline: drop the memo of a closed window',
        callback = function(args)
            local win = assert(tonumber(args.match))
            memos[win], drawn[win] = nil, nil
        end,
    })
    if config.override_local then
        qf_before = { value = vim.g.qf_disable_statusline }
        vim.g.qf_disable_statusline = 1
        vim.api.nvim_create_autocmd({ 'BufWinEnter', 'FileType', 'TermOpen' }, {
            group = group,
            desc = 'seamline: draw windows that set their own statusline',
            callback = function(args)
                take_over(args.buf)
            end,
        })
        take_over()
    end
    scheduler.setup(config, group)
    click.setup(config)
    vim.o.statusline = STATUSLINE
    vim.cmd 'redrawstatus!'
end

---Marks the cached value of segment `name` stale, so it is computed again: the entry under `key`, such as a buffer
---number for a buffer-scoped segment, or every entry of the segment without one.
---@param name string
---@param key? any
function M.invalidate(name, key)
    if not config then
        return
    end
    if not config.segments[name] then
        error(("seamline.invalidate: unknown segment '%s'"):format(tostring(name)), 2)
    end
    scheduler.request(name, key)
end

---Builds the statusline of the window Neovim is drawing; the `statusline` expression calls it.
---@return string
function M.draw()
    if not config then
        return ''
    end
    local global = context.global_statusline()
    local d = context.draw_ctx(nil, global)
    for i, line in ipairs(config.lines) do
        local accepted = true
        if line.when then
            local ok, result = pcall(line.when, d)
            if not ok then
                errors.report(('lines[%d].when'):format(i), result)
            end
            accepted = ok and result and true or false
        end
        if accepted then
            local memo_key = global and 0 or d.win
            local resolved_ok, resolved = pcall(compose.resolve, line, d, config.segments)
            if not resolved_ok then
                errors.report('draw', resolved)
                memos[memo_key] = nil
                scheduler.display(memo_key, {}, d, true)
                return ''
            end
            ---@cast resolved seamline.Resolved
            local memo = memos[memo_key]
            local how, changed
            if resolved.memoable then
                how, changed = match(memo, i, d, resolved)
            end
            scheduler.display(memo_key, resolved.entries, d, how == nil)
            if how == 'splice' and not splice(memo, line, config.segments, resolved, changed) then
                how = nil
            end
            if how then
                debug.record(d.win, memo.spans)
                drawn[d.win] = memo.str
                schedule_collection()
                return memo.str
            end
            local ok, str, spans, clean, split = pcall(compose.line, line, d, config.segments, resolved)
            if not ok then
                errors.report('draw', str)
                memos[memo_key] = nil
                return ''
            end
            if resolved.memoable and clean then
                local versions = {}
                for k, entry in ipairs(resolved.entries) do
                    versions[k] = entry and entry.version or 0
                end
                local slot_of, always = {}, {}
                for _, s in ipairs(split.slots) do
                    slot_of[s.index] = s
                    if s.volatile then
                        always[#always + 1] = s.index
                    end
                end
                memos[memo_key] = {
                    line = i,
                    active = d.active,
                    budget = d.budget,
                    entries = resolved.entries,
                    versions = versions,
                    str = str,
                    spans = spans,
                    pieces = split.pieces,
                    slot_of = slot_of,
                    always = always,
                }
            else
                memos[memo_key] = nil
            end
            debug.record(d.win, spans)
            drawn[d.win] = str
            schedule_collection()
            return str
        end
    end
    debug.record(d.win, nil)
    drawn[d.win] = nil
    scheduler.display(global and 0 or d.win, {}, d, true)
    return ''
end

---What `:checkhealth seamline` reports.
---@return { configured: boolean, rejected: string[] }
function M._status()
    return { configured = config ~= nil, rejected = rejected }
end

return M
