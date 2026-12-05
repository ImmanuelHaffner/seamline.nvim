-- Language server progress messages, with a spinner that ticks only while servers report progress.

local clock = require 'seamline.clock'
local util = require 'seamline.segments.util'

local M = {}

M.FRAMES = { '⠋', '⠙', '⠹', '⠸', '⠼', '⠴', '⠦', '⠧', '⠇', '⠏' }

---The lsp segment. Factory options: `frames`, the spinner, and `linger`, the milliseconds a message stays after the
---last progress report, default 1000. Any other field overrides the segment's.
---
---`vim.lsp.status()` consumes the messages it reports, so the segment keeps the latest one itself and counts as busy
---until `linger` passes without a new report; the spinner ticks every 100 ms while it is busy.
---@param opts? table
---@return table
function M.new(opts)
    local own, rest = util.split(opts, { 'frames', 'linger' })
    local frames = own.frames or M.FRAMES
    local linger = own.linger or 1000
    local message, reported = nil, nil
    return util.merge({
        scope = 'global',
        on = { 'LspProgress', 'LspAttach', 'LspDetach' },
        every = function(value)
            return value and 100 or nil
        end,
        provider = function()
            local now = clock.now()
            local status = vim.lsp.status()
            if status ~= '' then
                message, reported = status, now
            elseif reported and now - reported >= linger then
                message, reported = nil, nil
            end
            if not message then
                return nil
            end
            return { message = message, frame = frames[math.floor(now / 100) % #frames + 1] }
        end,
        fit = function(value, _, width)
            local head = ' ' .. value.frame .. ' '
            local room = width - vim.api.nvim_strwidth(head) - 1
            local text = util.truncate(value.message, room)
            return text == '' and head or head .. text .. ' '
        end,
        priority = 40,
    }, rest)
end

return M
