-- The command being typed, Neovim's `%S` item, in a slot.

local util = require 'seamline.segments.util'

local M = {}

---The showcmd segment; `opts` overrides the segment's fields. It shows something only with `showcmdloc` set to
---`statusline`, which is left to the user. Neovim evaluates `%S` whenever it draws, so the segment's own value never
---changes: it is constant, and a change of the command needs no draw of seamline's.
---@param opts? table
---@return table
function M.new(opts)
    return util.merge({
        scope = 'global',
        on = {},
        width = 10,
        provider = function()
            return true
        end,
        render = function()
            return { { raw = '%S' } }
        end,
    }, opts)
end

return M
