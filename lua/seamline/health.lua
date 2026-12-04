-- `:checkhealth seamline`: whether a configuration runs, and every error stored since the last setup.

local M = {}

function M.check()
    local health = vim.health
    local status = require('seamline')._status()
    health.start 'Configuration'
    if status.configured then
        health.ok 'setup succeeded; seamline draws the statusline'
    else
        health.warn 'no configuration is running: setup has not been called, or every call was rejected'
    end
    if #status.rejected > 0 then
        health.error('the latest setup was rejected:\n' .. table.concat(status.rejected, '\n'))
    end
    if not vim.o.termguicolors then
        health.warn "'termguicolors' is off, so seamline's colours are not shown"
    end

    health.start 'Errors'
    local list = require('seamline.errors').list()
    if #list == 0 then
        health.ok 'no errors'
    end
    for _, e in ipairs(list) do
        local times = e.count > 1 and (' (%d times)'):format(e.count) or ''
        health.error(('%s failed%s, last at %s: %s'):format(e.source, times, os.date('%H:%M:%S', e.time), e.message))
    end
end

return M
