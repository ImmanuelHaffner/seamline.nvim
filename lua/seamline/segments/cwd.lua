-- The working directory of each window, as much of it as fits.

local util = require 'seamline.segments.util'

local M = {}

---The cwd segment; `opts` overrides the segment's fields.
---@param opts? table
---@return table
function M.new(opts)
    return util.merge({
        scope = 'win',
        -- Keyed by the directory rather than the window: a window's cwd can change without `DirChanged`, under
        -- `noautocmd` or from `nvim_win_call`, and the key is derived anew on every draw.
        key = function(ctx)
            return ctx.cwd
        end,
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
