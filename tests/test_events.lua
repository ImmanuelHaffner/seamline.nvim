local H = require 'tests.helpers'

local eq, expect = MiniTest.expect.equality, MiniTest.expect

local child = H.new_child()
local T = H.new_set(
    { 'Pipeline/Scheduling', 'Pipeline/Cache', 'Pipeline/Draw', 'Segment specification' },
    { hooks = H.child_hooks(child) }
)

-- Every case: `_G.runs[key]` counts provider runs per entry key, as a string so integer keys survive RPC, and
-- `_G.notes` records notifications.
local PRELUDE = [[
    vim.o.laststatus = 2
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

---Sets up one segment `x` from the Lua table source `fields`, shown in a single line.
local function setup(fields)
    child.lua(PRELUDE)
    child.lua(('require("seamline").setup { segments = { x = %s }, lines = { { left = { "x" } } } }'):format(fields))
end

local function runs()
    return child.lua_get '_G.runs'
end

---Draws every window, after letting scheduled redraws run.
local function draw_all()
    H.flush(child)
    for _, win in ipairs(child.api.nvim_list_wins()) do
        H.line(child, win)
    end
end

---Opens a second buffer in a split and draws both windows, then forgets the runs so far; returns the windows and
---buffers as strings, the first window's first. The second window is current.
local function two_buffers()
    child.cmd 'edit a.txt'
    local a_win, a = child.api.nvim_get_current_win(), child.api.nvim_get_current_buf()
    child.cmd 'split b.txt'
    local b_win, b = child.api.nvim_get_current_win(), child.api.nvim_get_current_buf()
    draw_all()
    child.lua '_G.runs = {}'
    return { a_win = tostring(a_win), b_win = tostring(b_win), a = tostring(a), b = tostring(b), a_buf = a }
end

local function exec(event, opts)
    child.api.nvim_exec_autocmds(event, opts or {})
end

T['values are cached between events'] = function()
    setup [[{ scope = 'global', on = { { 'User', pattern = 'Tick' } }, provider = _G.counted() }]]
    for _ = 1, 10 do
        H.line(child)
    end
    eq(runs(), { global = 1 })
    child.cmd 'doautocmd User Tick'
    draw_all()
    eq(runs(), { global = 2 })
    eq(H.line(child).texts.x, ' 2 ')
end

T['an event with another pattern does not invalidate'] = function()
    setup [[{ scope = 'global', on = { { 'User', pattern = 'Tick' } }, provider = _G.counted() }]]
    H.line(child)
    child.cmd 'doautocmd User Other'
    draw_all()
    eq(runs(), { global = 1 })
end

T['buffer events target their buffer'] = function()
    setup [[{ on = 'TextChanged', provider = _G.counted 'buf' }]]
    local w = two_buffers()
    exec('TextChanged', { buffer = w.a_buf })
    draw_all()
    eq(runs(), { [w.a] = 1 })
end

T['editor-wide events invalidate everything'] = function()
    setup [[{ on = 'FocusGained', provider = _G.counted 'buf' }]]
    local w = two_buffers()
    exec 'FocusGained'
    draw_all()
    eq(runs(), { [w.a] = 1, [w.b] = 1 })
end

T['a buffer event on a window-scoped segment invalidates everything'] = function()
    setup [[{ scope = 'win', on = 'BufEnter', provider = _G.counted 'win' }]]
    local w = two_buffers()
    exec('BufEnter', { buffer = w.a_buf })
    draw_all()
    eq(runs(), { [w.a_win] = 1, [w.b_win] = 1 })
end

T['cursor events target the current window'] = function()
    -- The core cursor segment's declaration.
    setup [[{ scope = 'win', on = { 'CursorMoved', 'CursorMovedI', 'ModeChanged' }, provider = _G.counted 'win' }]]
    local w = two_buffers()
    exec 'CursorMoved'
    draw_all()
    eq(runs(), { [w.b_win] = 1 })
end

T['cursor events target the current buffer of a buffer-scoped segment'] = function()
    setup [[{ on = 'CursorMoved', provider = _G.counted 'buf' }]]
    local w = two_buffers()
    exec 'CursorMoved'
    draw_all()
    eq(runs(), { [w.b] = 1 })
end

T['a custom target narrows invalidation'] = function()
    setup [[{
        on = { { 'User', pattern = 'Diag', target = function(args) return args.data.buf end } },
        provider = _G.counted 'buf',
    }]]
    local w = two_buffers()
    exec('User', { pattern = 'Diag', data = { buf = w.a_buf } })
    draw_all()
    eq(runs(), { [w.a] = 1 })
end

T['a target returning nil invalidates everything'] = function()
    setup [[{ on = { { 'User', pattern = 'All', target = function() return nil end } }, provider = _G.counted 'buf' }]]
    local w = two_buffers()
    exec('User', { pattern = 'All' })
    draw_all()
    eq(runs(), { [w.a] = 1, [w.b] = 1 })
end

T['a failing target is reported and invalidates everything'] = function()
    setup [[{
        on = { { 'User', pattern = 'Bad', target = function() error 'no target' end } },
        provider = _G.counted 'buf',
    }]]
    local w = two_buffers()
    exec('User', { pattern = 'Bad' })
    draw_all()
    eq(runs(), { [w.a] = 1, [w.b] = 1 })
    H.expect_contains(child.lua_get '_G.notes[1].msg', 'no target')
end

T['invalidate by name and key'] = function()
    setup [[{ on = { { 'User', pattern = 'Never' } }, provider = _G.counted 'buf' }]]
    local w = two_buffers()
    child.lua('require("seamline").invalidate("x", ...)', { w.a_buf })
    draw_all()
    eq(runs(), { [w.a] = 1 })
    child.lua 'require("seamline").invalidate("x")'
    draw_all()
    eq(runs(), { [w.a] = 2, [w.b] = 1 })
end

T['invalidating an unknown segment is an error'] = function()
    setup [[{ provider = _G.counted() }]]
    expect.error(function()
        child.lua 'require("seamline").invalidate("nope")'
    end, "unknown segment 'nope'")
end

T['invalidations in one tick redraw once'] = function()
    -- Five segments, so that every invalidation changes an entry and requests a redraw of its own.
    child.lua(PRELUDE)
    child.lua [[
        local segments, names = {}, {}
        for i = 1, 5 do
            local name = 's' .. i
            segments[name] = { scope = 'global', on = { { 'User', pattern = 'Never' } }, provider = _G.counted() }
            names[i] = name
        end
        require('seamline').setup { segments = segments, lines = { { left = names } } }
    ]]
    H.line(child)
    child.lua [[
        _G.draws = 0
        local draw = require('seamline').draw
        require('seamline').draw = function() _G.draws = _G.draws + 1 return draw() end
        for i = 1, 5 do require('seamline').invalidate('s' .. i) end
    ]]
    H.flush(child)
    eq(child.lua_get '_G.draws', 1)
end

T['invalidating the current window redraws only its statusline'] = function()
    setup [[{ scope = 'win', on = { { 'User', pattern = 'Never' } }, provider = _G.counted 'win' }]]
    two_buffers()
    child.lua [[
        _G.drawn = {}
        local draw = require('seamline').draw
        require('seamline').draw = function() table.insert(_G.drawn, vim.g.statusline_winid) return draw() end
        require('seamline').invalidate('x', vim.api.nvim_get_current_win())
    ]]
    H.flush(child)
    eq(child.lua_get '_G.drawn', { child.api.nvim_get_current_win() })
end

T['volatile segments run on every draw'] = function()
    setup [[{ scope = 'global', provider = _G.counted() }]]
    H.line(child)
    local before = runs().global
    for _ = 1, 3 do
        H.line(child)
    end
    eq(runs().global - before, 3)
end

T['a segment with every is recomputed on every draw until timers exist'] = function()
    setup [[{ scope = 'global', every = 1000, provider = _G.counted() }]]
    H.line(child)
    local before = runs().global
    H.line(child)
    eq(runs().global - before, 1)
end

T['invalidating an async value keeps its version'] = function()
    local versions = child.lua [[
        local cache = require 'seamline.cache'
        local sync, async = cache.get('a', 1), cache.get('b', 1)
        cache.store(sync, 'v')
        cache.store(async, 'v')
        cache.mark_stale(sync)
        cache.mark_stale(async, true)
        return { sync.version, async.version, async.stale }
    ]]
    eq(versions, { 2, 1, true })
end

local function keys(name)
    return child.lua('return vim.tbl_keys(require("seamline.cache").entries(...))', { name })
end

T['closing a window drops its entries'] = function()
    setup [[{ scope = 'win', on = { { 'User', pattern = 'Never' } }, provider = _G.counted 'win' }]]
    local w = two_buffers()
    eq(#keys 'x', 2)
    child.cmd 'close'
    eq(keys 'x', { tonumber(w.a_win) })
end

T['wiping a buffer drops its entries'] = function()
    setup [[{ on = { { 'User', pattern = 'Never' } }, provider = _G.counted 'buf' }]]
    local w = two_buffers()
    child.cmd('bwipeout! ' .. w.b)
    eq(keys 'x', { w.a_buf })
end

T['closing a tab drops its entries'] = function()
    setup [[{ scope = 'tab', on = { { 'User', pattern = 'Never' } }, provider = _G.counted 'tab' }]]
    local first = child.api.nvim_get_current_tabpage()
    child.cmd 'tabnew'
    draw_all()
    H.line(child)
    child.cmd 'tabprevious'
    H.line(child)
    eq(#keys 'x', 2)
    child.cmd 'tabnext | tabclose'
    eq(keys 'x', { first })
end

T['repeated setup leaves one autocmd per trigger'] = function()
    local count = [[
        local n = {}
        for _, au in ipairs(vim.api.nvim_get_autocmds { group = 'Seamline' }) do
            n[au.event] = (n[au.event] or 0) + 1
        end
        return n
    ]]
    local fields = [[{ on = { 'BufEnter', 'FocusGained', { 'User', pattern = 'Tick' } }, provider = _G.counted 'buf' }]]
    setup(fields)
    local once = child.lua(count)
    for _ = 1, 10 do
        setup(fields)
    end
    eq(child.lua(count), once)
    -- Two WinClosed: one drops the window's entries, one its memo.
    eq(once, { BufEnter = 1, FocusGained = 1, User = 1, ColorScheme = 1, WinClosed = 2, BufWipeout = 1, TabClosed = 1 })
end

return T
