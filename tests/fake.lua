-- Fake async providers, installed in a child Neovim: each call is recorded with its context, and the test completes
-- it explicitly, with a value, an error, or not at all.

local M = {}

---@class seamline.test.FakeCall
---@field ctx table
---@field done fun(value: any, err: any)
---@field killed boolean whether seamline cancelled the run through its handle
---@field in_draw boolean whether the call happened while the statusline was evaluated

---A fake provider; `fake.provider` goes into a segment, `fake.calls` lists its calls in order.
function M.new()
    local fake = { calls = {} } ---@type { calls: seamline.test.FakeCall[], provider: function }
    function fake.provider(ctx, done)
        local call = { ctx = ctx, done = done, killed = false, in_draw = _G.in_draw == true }
        table.insert(fake.calls, call)
        return {
            kill = function()
                call.killed = true
            end,
        }
    end
    return fake
end

---Wraps seamline's draw so `_G.in_draw` is set while it runs.
function M.spy_draw()
    local seamline = require 'seamline'
    local draw = seamline.draw
    seamline.draw = function()
        _G.in_draw = true
        local ok, result = pcall(draw)
        _G.in_draw = false
        assert(ok, result)
        return result
    end
end

return M
