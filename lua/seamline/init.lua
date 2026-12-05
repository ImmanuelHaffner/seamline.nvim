---Configuration passed to `setup`; `seamline.spec` documents and validates its fields.
---@alias seamline.Opts table<string, any>

local cache = require 'seamline.cache'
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

---The last full draw of a statusline and what it depended on; a draw that finds all of it unchanged returns `str`.
---@class seamline.Memo
---@field line integer index of the line drawn
---@field active boolean
---@field budget integer
---@field entries (seamline.Entry|false)[] the entries the line resolved to, compared by identity
---@field versions integer[] their versions after the draw
---@field str string
---@field spans seamline.Spans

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
---Whether `memo` still holds for a draw of line `i` with these resolved entries.
local function hit(memo, i, d, resolved)
    if not (memo and memo.line == i and memo.active == d.active and memo.budget == d.budget) then
        return false
    end
    local entries = resolved.entries
    if #entries ~= #memo.entries then
        return false
    end
    for k, entry in ipairs(entries) do
        if entry ~= memo.entries[k] or (entry and entry.version ~= memo.versions[k]) then
            return false
        end
    end
    return true
end

---Removes everything the previous `setup` created: its autocmds, its cached values, memos and stored strings, its
---errors and debug spans, pending redraws, and every highlight group it defined.
function M._teardown()
    epoch = epoch + 1
    pcall(vim.api.nvim_del_augroup_by_name, 'Seamline')
    scheduler.reset()
    cache.reset()
    render.reset()
    debug.reset()
    errors.reset()
    hl.reset()
    drawn, memos, collection_scheduled = {}, {}, false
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
    scheduler.setup(config, group)
    vim.o.statusline = "%!v:lua.require'seamline'.draw()"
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
    local d = context.draw_ctx()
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
            local memo_key = vim.o.laststatus == 3 and 0 or d.win
            local resolved_ok, resolved = pcall(compose.resolve, line, d, config.segments)
            if not resolved_ok then
                errors.report('draw', resolved)
                memos[memo_key] = nil
                scheduler.display(memo_key, {}, d, true)
                return ''
            end
            ---@cast resolved seamline.Resolved
            local memo = memos[memo_key]
            local is_hit = resolved.memoable and hit(memo, i, d, resolved)
            scheduler.display(memo_key, resolved.entries, d, not is_hit)
            if is_hit then
                debug.record(d.win, memo.spans)
                drawn[d.win] = memo.str
                schedule_collection()
                return memo.str
            end
            local ok, str, spans, clean = pcall(compose.line, line, d, config.segments, resolved)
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
                memos[memo_key] = {
                    line = i,
                    active = d.active,
                    budget = d.budget,
                    entries = resolved.entries,
                    versions = versions,
                    str = str,
                    spans = spans,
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
    scheduler.display(vim.o.laststatus == 3 and 0 or d.win, {}, d, true)
    return ''
end

---What `:checkhealth seamline` reports.
---@return { configured: boolean, rejected: string[] }
function M._status()
    return { configured = config ~= nil, rejected = rejected }
end

return M
