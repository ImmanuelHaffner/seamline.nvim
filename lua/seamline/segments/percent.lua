-- How far through the buffer the cursor is, Neovim's `%p` item.

local util = require 'seamline.segments.util'

local M = {}

---The percent segment; `opts` overrides the segment's fields. The item is padded to three digits, so it always
---takes the four cells it declares, and Neovim evaluates it whenever it draws, so the segment is constant.
---@param opts? table
---@return table
function M.new(opts)
    return util.merge({
        scope = 'global',
        on = {},
        provider = function()
            return true
        end,
        render = function()
            return { { raw = '%3p%%', width = 4 } }
        end,
    }, opts)
end

return M
