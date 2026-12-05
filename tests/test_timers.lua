local H = require 'tests.helpers'

local eq = MiniTest.expect.equality

local child = H.new_child()
local T = H.new_set({ 'Pipeline/Scheduling', 'Pipeline/Draw' }, { hooks = H.child_hooks(child) })

-- Every case runs on the virtual clock. `_G.runs[key]` counts provider runs per entry key, as a string so integer
-- keys survive RPC, and `_G.notes` records notifications.
local PRELUDE = [[
    vim.o.laststatus = 2
    require('tests.clock').install()
    _G.runs = {}
    _G.notes = {}
    vim.notify = function(msg, level) table.insert(_G.notes, { msg = msg, level = level }) end
    _G.counted = function(field)
        return function(ctx)
            local key = tostring(ctx[field] or 'global')
            _G.runs[key] = (_G.runs[key] or 0) + 1
            return ' ' .. _G.runs[key] .. ' '
        end
    end
]]

---Sets up segments from the Lua table source `segments`, shown in one line in the order of `names`, and draws.
local function setup(segments, names)
    child.lua(PRELUDE)
    child.lua(
        ('require("seamline").setup { segments = %s, lines = { { left = %s } } }'):format(segments, vim.inspect(names))
    )
    H.settle(child)
    H.line(child)
end

---Sets up one segment `x` from the Lua table source `fields`.
local function setup_x(fields)
    setup('{ x = ' .. fields .. ' }', { 'x' })
end

local function runs(key)
    return child.lua_get('_G.runs[...]', { key or 'global' }) or 0
end

local function tick()
    child.cmd 'doautocmd User Tick'
    H.settle(child)
end

local function timers()
    return child.lua "return require('tests.clock').active()"
end

T['every refreshes on its interval'] = function()
    setup_x [[{ scope = 'global', every = 500, provider = _G.counted() }]]
    eq(runs(), 1)
    H.advance(child, 499)
    eq(runs(), 1)
    H.advance(child, 501)
    eq(runs(), 3)
    eq(H.line(child).texts.x, ' 3 ')
end

T['a timed value is cached between ticks'] = function()
    setup_x [[{ scope = 'global', every = 1000, provider = _G.counted() }]]
    child.lua [[
        _G.solves = 0
        local layout = require 'seamline.layout'
        local solve = layout.solve
        layout.solve = function(...) _G.solves = _G.solves + 1 return solve(...) end
    ]]
    for _ = 1, 5 do
        H.line(child)
    end
    eq(runs(), 1)
    eq(child.lua_get '_G.solves', 0)
end

T['segments with one interval share a timer'] = function()
    setup(
        [[{
            a = { scope = 'global', every = 500, provider = _G.counted() },
            b = { scope = 'global', every = 500, provider = _G.counted() },
            c = { scope = 'global', every = 700, provider = _G.counted() },
        }]],
        { 'a', 'b', 'c' }
    )
    eq(timers(), 2)
end

T['a function every ticks only while busy'] = function()
    setup_x [[{
        scope = 'global',
        every = function(busy) return busy and 100 or nil end,
        provider = function(ctx)
            _G.counted()(ctx)
            return _G.busy ~= false and ' busy ' or nil
        end,
    }]]
    H.advance(child, 300)
    eq(runs(), 4)
    child.lua '_G.busy = false'
    H.advance(child, 100)
    eq(runs(), 5)
    eq(timers(), 0)
    H.advance(child, 1000)
    eq(runs(), 5)
    eq(H.line(child).names, {})
end

T['a failing function every is reported and stops ticking'] = function()
    setup_x [[{ scope = 'global', every = function() return -1 end, provider = _G.counted() }]]
    H.settle(child)
    eq(timers(), 0)
    H.expect_contains(child.lua_get '_G.notes[1].msg', 'every must return a positive integer or nil')
end

T['debounce waits for quiet'] = function()
    setup_x [[{ scope = 'global', on = { { 'User', pattern = 'Tick' } }, debounce = 300, provider = _G.counted() }]]
    for _ = 1, 3 do
        tick()
        H.advance(child, 100)
    end
    -- The last invalidation came at 200.
    H.advance(child, 199)
    eq(runs(), 1)
    H.advance(child, 1)
    eq(runs(), 2)
    H.advance(child, 1000)
    eq(runs(), 2)
end

T['throttle applies first and last'] = function()
    -- seamline.invalidate goes through the same rate limit as events.
    setup_x [[{ scope = 'global', on = { { 'User', pattern = 'Never' } }, throttle = 300, provider = _G.counted() }]]
    local function invalidate()
        child.lua 'require("seamline").invalidate("x")'
        H.settle(child)
    end
    invalidate()
    eq(runs(), 2)
    H.advance(child, 100)
    invalidate()
    H.advance(child, 100)
    invalidate()
    H.advance(child, 99)
    eq(runs(), 2)
    H.advance(child, 1)
    eq(runs(), 3)
    -- The trailing invalidation opens a period of its own.
    invalidate()
    eq(runs(), 3)
    H.advance(child, 300)
    eq(runs(), 4)
    H.advance(child, 1000)
    eq(runs(), 4)
end

T['rate limits are per key'] = function()
    setup_x [[{ on = 'DiagnosticChanged', debounce = 300, provider = _G.counted 'buf' }]]
    child.cmd 'edit a.txt'
    local a = child.api.nvim_get_current_buf()
    child.cmd 'split b.txt'
    local b = child.api.nvim_get_current_buf()
    H.settle(child)
    for _, win in ipairs(child.api.nvim_list_wins()) do
        H.line(child, win)
    end
    local before = { a = runs(tostring(a)), b = runs(tostring(b)) }
    local function changed(buf)
        child.api.nvim_exec_autocmds('DiagnosticChanged', { buffer = buf })
        H.settle(child)
    end
    -- A's diagnostics change every 100 ms while B's change once, at 50.
    changed(a)
    H.advance(child, 50)
    changed(b)
    for _ = 1, 3 do
        H.advance(child, 50)
        H.advance(child, 50)
        changed(a)
    end
    H.advance(child, 60)
    eq(runs(tostring(b)) - before.b, 1)
    eq(runs(tostring(a)) - before.a, 0)
    H.advance(child, 300)
    eq(runs(tostring(a)) - before.a, 1)
end

T['repeated setup stops every timer'] = function()
    setup(
        [[{
            a = { scope = 'global', every = 500, provider = _G.counted() },
            b = { scope = 'global', every = function() return 100 end, provider = _G.counted() },
            c = { scope = 'global', on = { { 'User', pattern = 'Tick' } }, debounce = 300, provider = _G.counted() },
        }]],
        { 'a', 'b', 'c' }
    )
    tick()
    eq(timers(), 3)
    child.lua 'require("seamline").setup { segments = { y = { provider = function() return "y" end } }, lines = { { left = { "y" } } } }'
    eq(timers(), 0)
    local before = runs()
    H.advance(child, 5000)
    eq(runs(), before)
end

return T
