-- The working directory of each window, as much of it as fits.

local util = require 'seamline.segments.util'

local M = {}

---The cwd segment; `opts` overrides the segment's fields.
---@param opts? table
---@return table
function M.new(opts)
    return util.merge({
        scope = 'win',
        on = 'DirChanged',
        provider = function(ctx)
            return ctx.cwd
        end,
        fit = function(path, _, width)
            return ' ' .. util.widest(util.path_forms(path), width - 2) .. ' '
        end,
    }, opts)
end

return M
