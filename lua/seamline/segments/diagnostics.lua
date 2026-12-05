-- Diagnostic counts of the buffer, one chunk per severity.

local util = require 'seamline.segments.util'

local M = {}

-- By severity: the default label, the highlight group whose foreground colours it, and the click handler's name.
local SEVERITIES = {
    { label = 'E', fg = 'DiagnosticError', click = 'errors' },
    { label = 'W', fg = 'DiagnosticWarn', click = 'warnings' },
    { label = 'I', fg = 'DiagnosticInfo', click = 'info' },
    { label = 'H', fg = 'DiagnosticHint', click = 'hints' },
}

---The diagnostics segment. Factory option `labels`, a list of four labels by severity, default `E`, `W`, `I`, `H`.
---Each count is clickable through the handler of its severity in a table `on_click`: `errors`, `warnings`, `info`
---or `hints`. Any other field overrides the segment's.
---@param opts? table
---@return table
function M.new(opts)
    local own, rest = util.split(opts, { 'labels' })
    local labels = own.labels or {}
    return util.merge({
        on = 'DiagnosticChanged',
        provider = function(ctx)
            return vim.diagnostic.count(ctx.buf)
        end,
        render = function(counts)
            local chunks = {}
            for severity, s in ipairs(SEVERITIES) do
                local n = counts[severity]
                if n and n > 0 then
                    chunks[#chunks + 1] = { ' ' .. (labels[severity] or s.label) .. n, fg = s.fg, click = s.click }
                end
            end
            if #chunks > 0 then
                chunks[#chunks + 1] = ' '
            end
            return chunks
        end,
    }, rest)
end

return M
