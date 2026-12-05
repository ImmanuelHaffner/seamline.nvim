-- The working directory of each window, as much of it as fits.

local util = require 'seamline.segments.util'

local M = {}

---The cwd segment; `opts` overrides the segment's fields.
---@param opts? table
---@return table
function M.new(opts)
    local last_path, last_forms
    local function forms(path)
        if path ~= last_path then
            last_path, last_forms = path, util.path_forms(path)
        end
        return last_forms
    end
    return util.merge({
        scope = 'win',
        on = 'DirChanged',
        provider = function(ctx)
            return ctx.cwd
        end,
        fit = function(path, _, width)
            return ' ' .. util.widest(forms(path), width - 2) .. ' '
        end,
    }, opts)
end

return M
