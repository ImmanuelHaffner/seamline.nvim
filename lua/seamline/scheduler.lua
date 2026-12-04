-- Turns events into invalidations of cache entries, coalesces the redraws they request, and drops the entries of
-- closed windows, wiped buffers and closed tabs.

local cache = require 'seamline.cache'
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
                end
            end
        end
    end
end

---Creates an autocmd in `group` for every trigger of every segment, and those that drop entries.
---@param config seamline.Config
---@param group integer
function M.setup(config, group)
    segments = config.segments
    for name, segment in pairs(segments) do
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
                    M.invalidate(name, key)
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

---Forgets the configuration; a redraw requested before is dropped.
function M.reset()
    segments = {}
    redraw_pending, redraw_all = false, false
    epoch = epoch + 1
end

return M
