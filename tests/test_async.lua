local H = require 'tests.helpers'

local eq = MiniTest.expect.equality

local child = H.new_child()
local T = H.new_set(
    { 'Pipeline', 'Pipeline/Async providers', 'Pipeline/Draw', 'Errors' },
    { hooks = H.child_hooks(child) }
)

-- Every case runs on the virtual clock with segment `x` backed by the fake provider `_G.fakes.x`, and `_G.in_draw`
-- set while seamline draws. `_G.notes` records notifications. With laststatus=0 Neovim draws no statusline of its
-- own, so only the draws a case makes record what is displayed. Directories `da` and `db` exist.
local PRELUDE = [[
    vim.o.laststatus = 0
    require('tests.clock').install()
    require('tests.fake').spy_draw()
    _G.notes = {}
    vim.notify = function(msg, level) table.insert(_G.notes, { msg = msg, level = level }) end
    local root = vim.fn.tempname()
    for _, d in ipairs { 'da', 'db' } do vim.fn.mkdir(root .. '/' .. d, 'p') end
    vim.cmd.cd(root)
]]

---Sets up the async segment `x` with the fields of the Lua table source `fields` over the defaults: buffer scope,
---invalidated by `User Tick`, no retries.
local function setup(fields)
    child.lua(PRELUDE)
    H.fake_provider(child, 'x')
    child.lua(([[
        local x = vim.tbl_extend('force', {
            async = true,
            provider = _G.fakes.x.provider,
            on = { { 'User', pattern = 'Tick' } },
            retries = 0,
            hl = { bg = '#3b4252' },
        }, %s)
        require('seamline').setup { segments = { x = x }, lines = { { left = { 'x' } } } }
    ]]):format(fields or '{}'))
    H.settle(child)
end

local function calls()
    return H.fake_calls(child, 'x')
end

local function complete(i, value)
    H.complete(child, 'x', i, value)
end

local function fail(i, err)
    H.fail(child, 'x', i, err)
end

---Draws the current window, lets the runs it schedules start, and returns what `x` shows.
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

---The basenames of the buffers the calls ran for, from `from` on.
local function names(from)
    local list = {}
    for i, call in ipairs(calls()) do
        if i >= (from or 1) then
            list[#list + 1] = vim.fs.basename(call.ctx.name)
        end
    end
    return list
end

---Buffer `b` holds a value and is hidden, while buffer `a` is shown and has a value.
local function b_hidden()
    child.cmd 'edit b'
    draw()
    complete(1, ' b ')
    child.cmd 'edit a'
    draw()
    complete(2, ' a ')
    eq(names(), { 'b', 'a' })
end

T['Empty → Running when drawn'] = function()
    setup()
    eq(#calls(), 0)
    eq(draw(), nil)
    eq(#calls(), 1)
end

T['Running → Fresh when done'] = function()
    setup()
    draw()
    complete(1, ' v ')
    eq(draw(), ' v ')
    for _ = 1, 3 do
        draw()
    end
    eq(#calls(), 1)
end

T['Fresh → Running when invalidated and displayed'] = function()
    setup()
    draw()
    complete(1, ' v ')
    child.cmd 'doautocmd User Tick'
    -- Started by the invalidation itself, not by a draw.
    eq(#calls(), 2)
end

T['Fresh → Stale when invalidated and not displayed'] = function()
    setup()
    b_hidden()
    tick()
    eq(names(3), { 'a' })
end

T['Stale → Running when drawn'] = function()
    setup()
    b_hidden()
    tick()
    child.cmd 'buffer b'
    eq(draw(), ' b ')
    eq(names(3), { 'a', 'b' })
end

T['Running → Running when done after an invalidation, if displayed: the outdated value is stored'] = function()
    setup()
    draw()
    tick()
    eq(#calls(), 1)
    complete(1, ' old ')
    eq(#calls(), 2)
    eq(draw(), ' old ')
    complete(2, ' new ')
    eq(draw(), ' new ')
end

T['Running → Stale when done after an invalidation, if not displayed'] = function()
    setup()
    child.cmd 'edit b'
    draw()
    child.cmd 'edit a'
    draw()
    eq(names(), { 'b', 'a' })
    tick()
    complete(1, ' b ')
    complete(2, ' a ')
    -- a is displayed and starts again; b waits for a draw.
    eq(names(3), { 'a' })
    child.cmd 'buffer b'
    eq(draw(), ' b ')
    eq(names(3), { 'a', 'b' })
end

T['Running → Failed when the run fails'] = function()
    setup()
    draw()
    fail(1, 'boom')
    for _ = 1, 3 do
        draw()
    end
    eq(#calls(), 1)
    H.expect_contains(notes()[1].msg, 'boom')
end

T['Failed → Running when invalidated and displayed'] = function()
    setup()
    draw()
    fail(1, 'boom')
    child.cmd 'doautocmd User Tick'
    eq(#calls(), 2)
end

T['Failed → Stale when invalidated and not displayed'] = function()
    setup()
    child.cmd 'edit b'
    draw()
    fail(1, 'boom')
    child.cmd 'edit a'
    draw()
    complete(2, ' a ')
    tick()
    eq(names(3), { 'a' })
    child.cmd 'buffer b'
    draw()
    eq(names(3), { 'a', 'b' })
end

T['a draw never waits'] = function()
    setup()
    draw()
    complete(1, ' v1 ')
    tick()
    eq(#calls(), 2)
    eq(draw(), ' v1 ')
end

T['placeholder shows before the first value'] = function()
    setup [[{ placeholder = ' … ' }]]
    eq(draw(), ' … ')
    complete(1, ' v ')
    eq(draw(), ' v ')
end

T['no placeholder shows nothing before the first value'] = function()
    setup()
    eq(H.line(child).names, {})
end

T['one run at a time'] = function()
    setup()
    draw()
    for _ = 1, 3 do
        tick()
        draw()
    end
    eq(#calls(), 1)
end

T['a steady stream of invalidations keeps the line moving'] = function()
    setup()
    draw()
    for i = 1, 3 do
        tick()
        complete(i, (' v%d '):format(i))
        eq(draw(), (' v%d '):format(i))
    end
end

---Forty buffers with values, `f40` shown in one window and `f1` in a split.
local function forty()
    setup [[{ on = 'FocusGained' }]]
    child.lua [[
        local clock = require 'tests.clock'
        for i = 1, 40 do
            vim.cmd('edit f' .. i)
            vim.api.nvim_eval_statusline(vim.o.statusline, { winid = vim.api.nvim_get_current_win() })
            clock.settle()
            local list = _G.fakes.x.calls
            list[#list].done(' f' .. i .. ' ')
            clock.settle()
        end
        vim.cmd 'split f1'
    ]]
    for _, win in ipairs(child.api.nvim_list_wins()) do
        H.line(child, win)
    end
    H.settle(child)
    eq(#calls(), 40)
end

T['invalidation starts displayed entries only'] = function()
    forty()
    child.cmd 'doautocmd FocusGained'
    H.settle(child)
    local started = names(41)
    table.sort(started)
    eq(started, { 'f1', 'f40' })
end

T['hidden entries catch up on draw'] = function()
    forty()
    child.cmd 'doautocmd FocusGained'
    H.settle(child)
    child.cmd 'buffer f20'
    draw()
    eq(names(43), { 'f20' })
end

T["a run's context is built when it starts"] = function()
    -- The trap: a run started from the last draw's context after DirChanged would see the directory just left.
    setup [[{ scope = 'win', on = 'DirChanged' }]]
    child.cmd 'cd da'
    draw()
    complete(1, ' a ')
    child.cmd 'cd ../db'
    H.settle(child)
    eq(vim.fs.basename(calls()[2].ctx.cwd), 'db')
end

T["a keyed run's context derives the entry's key"] = function()
    setup [[{ scope = 'win', key = function(ctx) return ctx.cwd end, on = 'DirChanged' }]]
    child.cmd 'cd da'
    draw()
    complete(1, ' a ')
    child.cmd 'cd ../db'
    H.settle(child)
    -- The entry of a is no longer derived from the window, so nothing runs for it with b's context.
    eq(#calls(), 1)
    draw()
    eq(vim.fs.basename(calls()[2].ctx.cwd), 'db')
    complete(2, ' b ')
    eq(draw(), ' b ')
end

T['done from a fast context is stored'] = function()
    setup [[{
        provider = function(ctx, done)
            local async
            async = vim.uv.new_async(function()
                done(' fast ')
                async:close()
            end)
            async:send()
        end,
    }]]
    draw()
    child.lua [[
        vim.wait(1000, function()
            return vim.api.nvim_eval_statusline(vim.o.statusline, {}).str:find('fast', 1, true) ~= nil
        end, 1)
    ]]
    eq(draw(), ' fast ')
end

T['a timeout cancels through the handle and ignores a late done'] = function()
    setup [[{ timeout = 100 }]]
    draw()
    H.advance(child, 99)
    eq(calls()[1].killed, false)
    H.advance(child, 1)
    eq(calls()[1].killed, true)
    H.expect_contains(notes()[1].msg, 'timed out after 100 ms')
    complete(1, ' late ')
    eq(H.line(child).names, {})
end

T['a failure keeps the value'] = function()
    setup()
    draw()
    complete(1, ' v ')
    tick()
    fail(2, 'boom')
    eq(draw(), ' v ')
    tick()
    fail(3, 'boom again')
    eq(draw(), ' v ')
    eq(#notes(), 1)
end

T['a provider that raises fails its run'] = function()
    setup [[{ provider = function() error 'raised' end }]]
    draw()
    H.expect_contains(notes()[1].msg, 'raised')
    eq(H.line(child).names, {})
end

T['the draw path schedules runs but never starts one'] = function()
    setup()
    child.cmd 'edit b'
    draw()
    complete(1, ' b ')
    child.cmd 'edit a'
    draw()
    tick()
    child.cmd 'buffer b'
    draw()
    eq(#calls() >= 3, true)
    for _, call in ipairs(calls()) do
        eq(call.in_draw, false)
    end
end

T['closing a window cancels the run of its entry'] = function()
    setup [[{ scope = 'win' }]]
    child.cmd 'split'
    draw()
    child.cmd 'close'
    H.settle(child)
    eq(calls()[1].killed, true)
end

T['repeated setup cancels runs'] = function()
    setup()
    draw()
    child.lua [[require('seamline').setup { segments = { y = { provider = function() return 'y' end } }, lines = { { left = { 'y' } } } }]]
    eq(calls()[1].killed, true)
    complete(1, ' late ')
    eq(H.line(child).names, { 'y' })
end

return T
