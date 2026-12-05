-- The only source of time for seamline: the current time and timers, replaceable so tests can run a virtual clock.

local M = {}

---@class seamline.Timer
---@field start fun(self: seamline.Timer, ms: integer, repeat_ms: integer, cb: fun())
---@field stop fun(self: seamline.Timer)
---@field close fun(self: seamline.Timer)

---@class seamline.ClockImpl
---@field now fun(): integer milliseconds, monotonic
---@field time fun(): integer seconds since the epoch, for display
---@field timer fun(): seamline.Timer

---@type seamline.ClockImpl
local REAL = {
    now = function()
        return vim.uv.now()
    end,
    time = function()
        return os.time()
    end,
    timer = function()
        local handle = assert(vim.uv.new_timer())
        local timer = {}
        function timer:start(ms, repeat_ms, cb)
            handle:start(ms, repeat_ms, vim.schedule_wrap(cb))
        end
        function timer:stop()
            if not handle:is_closing() then
                handle:stop()
            end
        end
        function timer:close()
            if not handle:is_closing() then
                handle:stop()
                handle:close()
            end
        end
        return timer
    end,
}

local impl = REAL

---Milliseconds on a monotonic clock.
---@return integer
function M.now()
    return impl.now()
end

---Seconds since the epoch, the wall-clock time of an event for display.
---@return integer
function M.time()
    return impl.time()
end

---A new timer, stopped. `start(ms, repeat_ms, cb)` calls `cb` on the main loop after `ms`, then every `repeat_ms`
---unless that is 0; starting a running timer restarts it.
---@return seamline.Timer
function M.timer()
    return impl.timer()
end

---Replaces the clock, or restores the real one without an argument. Timers created before keep their clock.
---@param new? seamline.ClockImpl
function M.set_impl(new)
    impl = new or REAL
end

return M
