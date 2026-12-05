-- The virtual clock, installed in a child Neovim: time moves only when a test advances it, and timers fire in
-- order, with every callback they schedule run before the next one fires, as the real event loop would.

local M = {}

local now = 0
local timers = {} ---@type table<table, true> started timers
local created = 0 -- orders timers due at the same time by creation
local pending = 0 -- callbacks scheduled with vim.schedule and not yet run

local function new_timer()
    created = created + 1
    local timer = { order = created }
    function timer:start(ms, repeat_ms, cb)
        assert(not self.closed, 'start on a closed timer')
        self.due, self.every, self.cb = now + ms, repeat_ms, cb
        timers[self] = true
    end
    function timer:stop()
        timers[self] = nil
    end
    function timer:close()
        timers[self] = nil
        self.closed = true
    end
    return timer
end

---Replaces seamline's clock with this one, at time 0, and counts scheduled callbacks so `settle` knows when the
---event loop is idle. Call before `setup`.
function M.install()
    now, timers, created = 0, {}, 0
    local schedule = vim.schedule
    ---@diagnostic disable-next-line: duplicate-set-field
    vim.schedule = function(fn)
        pending = pending + 1
        return schedule(function()
            pending = pending - 1
            fn()
        end)
    end
    require('seamline.clock').set_impl {
        now = function()
            return now
        end,
        time = function()
            return 1800000000 + math.floor(now / 1000)
        end,
        timer = new_timer,
    }
end

---Runs the event loop until no callback scheduled with `vim.schedule` remains, including those scheduled meanwhile.
function M.settle()
    if not vim.wait(1000, function()
        return pending == 0
    end, 1) then
        error 'the event loop did not settle within a second'
    end
end

---The started timer due next, no later than `limit`.
local function next_due(limit)
    local best
    for timer in pairs(timers) do
        local earlier = not best or timer.due < best.due or timer.due == best.due and timer.order < best.order
        if timer.due <= limit and earlier then
            best = timer
        end
    end
    return best
end

---Moves time forward by `ms`, firing every timer that comes due, in order, and settling after each.
---@param ms integer
function M.advance(ms)
    local target = now + ms
    M.settle()
    while true do
        local timer = next_due(target)
        if not timer then
            break
        end
        now = timer.due
        if timer.every > 0 then
            timer.due = timer.due + timer.every
        else
            timers[timer] = nil
        end
        timer.cb()
        M.settle()
    end
    now = target
end

---The number of started timers.
---@return integer
function M.active()
    local n = 0
    for _ in pairs(timers) do
        n = n + 1
    end
    return n
end

return M
