-- The register a macro is being recorded into, hidden unless recording.

local util = require 'seamline.segments.util'

local M = {}

---The macro segment; `opts` overrides the segment's fields.
---@param opts? table
---@return table
function M.new(opts)
    return util.merge({
        scope = 'global',
        on = { 'RecordingEnter', 'RecordingLeave' },
        -- Recomputed by the draw after the event, by when RecordingLeave has ended the recording.
        provider = function()
            local reg = vim.fn.reg_recording()
            return reg ~= '' and reg or nil
        end,
        render = function(reg)
            return ' @' .. reg .. ' '
        end,
    }, opts)
end

return M
