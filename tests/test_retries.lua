local H = require 'tests.helpers'

local eq = MiniTest.expect.equality

local child = H.new_child()
local T = H.new_set({ 'Pipeline/Async providers', 'Errors' }, { hooks = H.child_hooks(child) })

-- Every case runs on the virtual clock with segment `x` backed by the fake provider `_G.fakes.x`, at the default
-- `retries` and `retry_delay`. With laststatus=0 only the draws a case makes record what is displayed.
local PRELUDE = [[
    vim.o.laststatus = 0
    require('tests.clock').install()
    _G.notes = {}
    vim.notify = function(msg, level) table.insert(_G.notes, { msg = msg, level = level }) end
]]

local function setup(fields)
    child.lua(PRELUDE)
    H.fake_provider(child, 'x')
    child.lua(([[
        local x = vim.tbl_extend('force', {
            async = true,
            provider = _G.fakes.x.provider,
            on = { { 'User', pattern = 'Tick' } },
            hl = { bg = '#3b4252' },
        }, %s)
        require('seamline').setup { segments = { x = x }, lines = { { left = { 'x' } } } }
    ]]):format(fields or '{}'))
    H.settle(child)
end

local function count()
    return #H.fake_calls(child, 'x')
end

local function fail(i)
    H.fail(child, 'x', i, 'boom ' .. i)
end

local function draw()
    local text = H.line(child).texts.x
    H.settle(child)
    return text
end

local function tick()
    child.cmd 'doautocmd User Tick'
    H.settle(child)
end

local function notes()
    return child.lua_get '_G.notes'
end

local function now()
    return child.lua "return require('seamline.clock').now()"
end

---Fails every attempt from call `from` on as it starts, and returns the times they started at, until none starts
---within `ms`.
local function fail_all(from, ms)
    local times = {}
    local elapsed, i = 0, from
    while elapsed <= ms do
        if count() >= i then
            times[#times + 1] = now()
            fail(i)
            i = i + 1
        else
            H.advance(child, 100)
            elapsed = elapsed + 100
        end
    end
    return times
end

T['defaults try at 0, 1 and 3 seconds, then give up'] = function()
    setup()
    draw()
    eq(fail_all(1, 10000), { 0, 1000, 3000 })
    eq(#notes(), 1)
    H.expect_contains(notes()[1].msg, 'boom 3')
    -- Failed: drawn like a fresh entry, never retried on draw.
    draw()
    eq(count(), 3)
end

T['backoff counts as in flight'] = function()
    setup()
    draw()
    fail(1)
    draw()
    draw()
    eq(count(), 1)
    H.advance(child, 999)
    eq(count(), 1)
    H.advance(child, 1)
    eq(count(), 2)
end

T['invalidation during backoff restarts at once with full attempts'] = function()
    setup()
    draw()
    fail(1)
    H.advance(child, 500)
    tick()
    eq(count(), 2)
    -- Three more attempts, 1 and 3 seconds apart again.
    local start = now()
    local times = fail_all(2, 10000)
    eq(#times, 3)
    eq({ times[1] - start, times[2] - start, times[3] - start }, { 0, 1000, 3000 })
end

T['invalidation during a failing run restarts at once with full attempts'] = function()
    setup()
    draw()
    fail(1)
    H.advance(child, 1000)
    eq(count(), 2)
    tick()
    fail(2)
    -- No delay: the failure arrived after the inputs changed.
    eq(count(), 3)
    local start = now()
    local times = fail_all(3, 10000)
    eq({ times[1] - start, times[2] - start, times[3] - start }, { 0, 1000, 3000 })
    eq(#notes(), 1)
end

T['an entry not displayed when the delay ends becomes stale'] = function()
    setup()
    child.cmd 'edit b'
    draw()
    fail(1)
    child.cmd 'edit a'
    draw()
    H.complete(child, 'x', 2, ' a ')
    H.advance(child, 1000)
    -- b is hidden, so its retry does not run; its next draw starts a full set of attempts.
    eq(count(), 2)
    child.cmd 'buffer b'
    draw()
    eq(count(), 3)
    local start = now()
    local times = fail_all(3, 10000)
    eq({ times[1] - start, times[2] - start, times[3] - start }, { 0, 1000, 3000 })
end

T['success resets the count'] = function()
    setup()
    draw()
    fail(1)
    H.advance(child, 1000)
    H.complete(child, 'x', 2, ' v ')
    eq(draw(), ' v ')
    tick()
    eq(count(), 3)
    local start = now()
    fail(3)
    H.advance(child, 1000)
    eq(count(), 4)
    fail(4)
    H.advance(child, 2000)
    eq(count(), 5)
    eq(now() - start, 3000)
end

T['a failure recovered by a retry stays silent'] = function()
    setup()
    draw()
    fail(1)
    H.advance(child, 1000)
    H.complete(child, 'x', 2, ' v ')
    eq(notes(), {})
    eq(draw(), ' v ')
end

T['failures a retry recovers are still recorded for checkhealth'] = function()
    setup()
    draw()
    fail(1)
    local list = child.lua "return require('seamline.errors').list()"
    eq(#list, 1)
    H.expect_contains(list[1].message, 'boom 1')
end

T['nil is a value, never retried'] = function()
    setup [[{ placeholder = ' … ' }]]
    eq(draw(), ' … ')
    H.complete(child, 'x', 1, nil)
    H.advance(child, 10000)
    eq(count(), 1)
    eq(H.line(child).names, {})
    eq(notes(), {})
end

T['repeated setup discards a pending retry'] = function()
    setup()
    draw()
    fail(1)
    child.lua [[require('seamline').setup { segments = { y = { provider = function() return 'y' end } }, lines = { { left = { 'y' } } } }]]
    eq(child.lua "return require('tests.clock').active()", 0)
    H.advance(child, 10000)
    eq(count(), 1)
end

return T
