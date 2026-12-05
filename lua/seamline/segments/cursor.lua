-- The cursor's line and virtual column, and the size of the selection in visual mode, in a slot.

local util = require 'seamline.segments.util'

local M = {}

---The size of the current window's visual selection, or nil outside visual mode.
local function selection()
    local mode = vim.api.nvim_get_mode().mode:sub(1, 1)
    if mode ~= 'v' and mode ~= 'V' and mode ~= '\22' then
        return nil
    end
    local lines = math.abs(vim.fn.line '.' - vim.fn.line 'v') + 1
    if mode == 'V' then
        return lines .. 'L'
    end
    local cols = math.abs(vim.fn.virtcol '.' - vim.fn.virtcol 'v') + 1
    if mode == '\22' then
        return lines .. 'x' .. cols
    end
    if lines > 1 then
        return lines .. 'L'
    end
    return cols .. 'C'
end

---The cursor segment; `opts` overrides the segment's fields.
---@param opts? table
---@return table
function M.new(opts)
    return util.merge({
        scope = 'win',
        on = { 'CursorMoved', 'CursorMovedI', 'ModeChanged' },
        width = 10,
        provider = function(ctx)
            local pos = vim.api.nvim_win_get_cursor(ctx.win)
            local value = { line = pos[1], col = vim.fn.virtcol({ pos[1], pos[2] + 1 }, false, ctx.win) }
            if ctx.win == vim.api.nvim_get_current_win() then
                value.selection = selection()
            end
            return value
        end,
        render = function(c)
            local text = c.line .. ',' .. c.col
            return c.selection and text .. ' ' .. c.selection or text
        end,
    }, opts)
end

return M
