-- The current and total matches of the last search pattern, in the current window.

local util = require 'seamline.segments.util'

local M = {}

---The search segment; `opts` overrides the segment's fields. Only the current window shows it, since
---`searchcount()` counts around the current window's cursor.
---@param opts? table
---@return table
function M.new(opts)
    return util.merge({
        scope = 'win',
        on = { { 'CmdlineLeave', pattern = { '/', '?' } }, 'CursorMoved', 'WinEnter' },
        provider = function(ctx)
            if ctx.win ~= vim.api.nvim_get_current_win() then
                return nil
            end
            -- An invalid pattern raises.
            local ok, count = pcall(vim.fn.searchcount, { maxcount = 0 })
            if not ok or (count.total or 0) == 0 then
                return nil
            end
            return { current = count.current, total = count.total }
        end,
        render = function(count)
            return (' %d/%d '):format(count.current, count.total)
        end,
    }, opts)
end

return M
