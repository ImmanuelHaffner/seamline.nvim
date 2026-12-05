-- Click handlers: stable ids assigned at setup, the markers that make statusline text clickable, and the one global
-- dispatcher Neovim calls through `v:lua`.

local cache = require 'seamline.cache'
local context = require 'seamline.context'
local errors = require 'seamline.errors'

local M = {}

---@class seamline.Click
---@field button string `'l'`, `'r'`, `'m'`, …
---@field clicks integer
---@field shift boolean
---@field ctrl boolean
---@field alt boolean
---@field meta boolean
---@field win integer the window whose statusline was clicked

local segments = {} ---@type table<string, seamline.Segment>
-- By id: the segment and the handler.
local handlers = {} ---@type { segment: string, fn: function }[]
-- The markers a segment is drawn with, by segment and `on_click` value, so a line entry's override has its own.
local markers = {} ---@type table<string, table<function|table, seamline.ClickMarkers>>

local function open(id)
    return '%' .. id .. '@v:lua.SeamlineClick@'
end

local function register(name, on_click)
    local by_value = markers[name] or {}
    markers[name] = by_value
    if by_value[on_click] then
        return
    end
    local result = { close = '%X' }
    if type(on_click) == 'function' then
        handlers[#handlers + 1] = { segment = name, fn = on_click }
        result.whole = open(#handlers)
    else
        result.names = {}
        -- Sorted, so ids do not depend on table order.
        local keys = vim.tbl_keys(on_click)
        table.sort(keys)
        for _, key in ipairs(keys) do
            handlers[#handlers + 1] = { segment = name, fn = on_click[key] }
            result.names[key] = open(#handlers)
        end
    end
    by_value[on_click] = result
end

---Assigns an id to every handler: per segment, per name, and per line entry that overrides `on_click`.
---@param config seamline.Config
function M.setup(config)
    segments = config.segments
    local names = vim.tbl_keys(segments)
    table.sort(names)
    for _, name in ipairs(names) do
        if segments[name].on_click then
            register(name, segments[name].on_click)
        end
    end
    for _, line in ipairs(config.lines) do
        for _, group in ipairs { 'left', 'center', 'right' } do
            for _, line_entry in ipairs(line[group]) do
                if line_entry.overrides.on_click then
                    register(line_entry.name, line_entry.overrides.on_click)
                end
            end
        end
    end
end

---The click markers a line entry's segment is drawn with; nil when it is not clickable.
---@param segment seamline.Segment
---@param line_entry seamline.LineEntry
---@return seamline.ClickMarkers?
function M.markers_of(segment, line_entry)
    local on_click = line_entry.overrides.on_click or segment.on_click
    return on_click and markers[segment.name] and markers[segment.name][on_click]
end

---Called by Neovim for a click on a region of handler `id`: finds the entry of the window clicked, builds its scope
---context live, and calls the handler with the entry's value, the context and the decoded click.
---@param id integer
---@param clicks integer
---@param button string
---@param mods string
function M.dispatch(id, clicks, button, mods)
    local handler = handlers[id]
    if not handler then
        return
    end
    local segment = segments[handler.segment]
    local win = vim.fn.getmousepos().winid
    if vim.o.laststatus == 3 or win == 0 or not vim.api.nvim_win_is_valid(win) then
        win = vim.api.nvim_get_current_win()
    end
    local d = context.draw_ctx(win)
    local ctx = context.scope_ctx(segment.scope, d)
    local key = context.scope_key(segment.scope, d) ---@type any
    if segment.key then
        local ok, result = pcall(segment.key, ctx)
        key = ok and result or nil
    end
    local entry = key ~= nil and cache.entries(segment.name)[key] or nil
    ---@type seamline.Click
    local click = {
        button = button,
        clicks = clicks,
        shift = mods:find('s', 1, true) ~= nil,
        ctrl = mods:find('c', 1, true) ~= nil,
        alt = mods:find('a', 1, true) ~= nil,
        meta = mods:find('m', 1, true) ~= nil,
        win = win,
    }
    local ok, err = pcall(handler.fn, entry and entry.value, ctx, click)
    if not ok then
        -- A click is deliberate, so every failure is reported rather than only the first.
        errors.report('click on ' .. segment.name, err, true)
    end
end

---Forgets every id.
function M.reset()
    segments, handlers, markers = {}, {}, {}
end

-- The one global seamline defines: `v:lua` can only reach Lua through a global.
_G.SeamlineClick = M.dispatch

return M
