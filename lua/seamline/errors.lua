-- Errors raised by user functions: stored for `:checkhealth seamline`, and notified once per source.

local clock = require 'seamline.clock'

local M = {}

---@class seamline.StoredError
---@field source string what failed, such as `segment git` or `lines[2].when`
---@field message string
---@field time integer seconds since the epoch
---@field count integer

local stored = {} ---@type table<string, seamline.StoredError>
local order = {} ---@type string[]
local notified = {} ---@type table<string, true>

local function notify(source, message)
    -- Deferred: most errors arise while the statusline is evaluated, where notifying is unsafe.
    vim.schedule(function()
        vim.notify(('seamline: %s failed: %s'):format(source, message), vim.log.levels.ERROR)
    end)
end

---Records an error of `source` for `:checkhealth seamline` without notifying, as for a failure a retry may recover.
---@param source string
---@param err any
---@return string message
function M.store(source, err)
    local message = tostring(err)
    local entry = stored[source]
    if entry then
        entry.message, entry.time, entry.count = message, clock.time(), entry.count + 1
    else
        stored[source] = { source = source, message = message, time = clock.time(), count = 1 }
        order[#order + 1] = source
    end
    return message
end

---Records an error of `source`; the first one of each source is notified, later ones only stored, unless
---`always` asks for a notification every time.
---@param source string
---@param err any
---@param always? boolean
function M.report(source, err, always)
    local message = M.store(source, err)
    if always or not notified[source] then
        notified[source] = true
        notify(source, message)
    end
end

---Every stored error, in the order their sources first failed.
---@return seamline.StoredError[]
function M.list()
    return vim.tbl_map(function(source)
        return stored[source]
    end, order)
end

---Forgets every error, so each source is notified again.
function M.reset()
    stored, order, notified = {}, {}, {}
end

return M
