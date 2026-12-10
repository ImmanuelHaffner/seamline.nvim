-- Language server progress, one message per task, with a spinner that ticks only while a task runs.

local clock = require 'seamline.clock'
local util = require 'seamline.segments.util'

local M = {}

M.FRAMES = { '⠋', '⠙', '⠹', '⠸', '⠼', '⠴', '⠦', '⠧', '⠇', '⠏' }

---@class seamline.LspTask
---@field id string the client's id and the progress token
---@field client integer
---@field token lsp.ProgressToken
---@field title string
---@field message? string
---@field percentage? number

---Formats tasks as `vim.lsp.status()` formats reports: `title: message` each, joined with `, `, behind the highest
---percentage.
---@param tasks seamline.LspTask[]
---@return string
local function format(tasks)
    local percentage, parts = nil, {}
    for _, task in ipairs(tasks) do
        parts[#parts + 1] = task.message and (task.title .. ': ' .. task.message) or task.title
        if task.percentage then
            percentage = math.max(percentage or 0, task.percentage)
        end
    end
    local text = table.concat(parts, ', ')
    return percentage and ('%3d%%: %s'):format(percentage, text) or text
end

---The lsp segment. Factory options: `frames`, the spinner, and `linger`, the milliseconds the last message stays once
---no task runs, default 1000. Any other field overrides the segment's.
---
---Neovim queues every progress report of a client, and `vim.lsp.status()` joins all those queued since it last ran,
---so a server reporting every 50 ms would show its title once per report between two draws. The segment drains the
---queues itself instead and keeps one task per progress token, from its first report to its `end`, each report
---updating it. A queue holds 50 reports and drops the oldest, so an `end` can be lost; a task therefore also ends once
---its token leaves the client's `progress.pending`, which Neovim updates as each report arrives, or its client stops.
---It counts as busy while a task runs, and until `linger` passes after the last one ended; the spinner ticks every
---100 ms while it is busy.
---@param opts? table
---@return table
function M.new(opts)
    local own, rest = util.split(opts, { 'frames', 'linger' })
    local frames = own.frames or M.FRAMES
    local linger = own.linger or 1000
    ---@type seamline.LspTask[]
    local tasks = {}
    local message, idle_since = nil, nil

    ---Applies the reports queued since the last run, returning the tasks that ended among them.
    ---@return seamline.LspTask[]
    local function drain()
        local live, ended = {}, {}
        for _, client in ipairs(vim.lsp.get_clients()) do
            live[client.id] = client
            for progress in client.progress do
                local value = progress.value
                -- Anything else is not work done progress and has no format to show.
                if type(value) == 'table' and value.kind then
                    local id = client.id .. ':' .. tostring(progress.token)
                    local index
                    for i, task in ipairs(tasks) do
                        if task.id == id then
                            index = i
                            break
                        end
                    end
                    local task = tasks[index] or { id = id, client = client.id, token = progress.token, title = '' }
                    -- A report without a message or percentage leaves the previous one valid.
                    task.title = value.title or task.title
                    task.message = value.message or task.message
                    task.percentage = value.percentage or task.percentage
                    if value.kind == 'end' then
                        if index then
                            table.remove(tasks, index)
                        end
                        ended[#ended + 1] = task
                    elseif not index then
                        tasks[#tasks + 1] = task
                    end
                end
            end
        end
        tasks = vim.tbl_filter(function(task)
            local client = live[task.client]
            return client ~= nil and client.progress.pending[task.token] ~= nil
        end, tasks)
        return ended
    end

    return util.merge({
        scope = 'global',
        on = { 'LspProgress', 'LspAttach', 'LspDetach' },
        every = function(value)
            return value and 100 or nil
        end,
        provider = function()
            local now = clock.now()
            local ended = drain()
            if #tasks > 0 then
                message, idle_since = format(tasks), nil
            elseif #ended > 0 then
                message, idle_since = format(ended), now
            elseif message then
                idle_since = idle_since or now
                if now - idle_since >= linger then
                    message, idle_since = nil, nil
                end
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
