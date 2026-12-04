local H = require 'tests.helpers'

local eq = MiniTest.expect.equality

local child = H.new_child()
local T = H.new_set(
    { 'Segment specification/Cache keys', 'Pipeline/Cache', 'Pipeline/Scheduling', 'Errors' },
    { hooks = H.child_hooks(child) }
)

-- `_G.runs` lists the key of every provider run; `_G.notes` records notifications. Directories `a` and `b` exist
-- under the child's working directory.
local PRELUDE = [[
    vim.o.laststatus = 2
    _G.runs, _G.notes = {}, {}
    vim.notify = function(msg, level) table.insert(_G.notes, { msg = msg, level = level }) end
    local root = vim.fn.tempname()
    for _, d in ipairs { 'a', 'b' } do vim.fn.mkdir(root .. '/' .. d, 'p') end
    vim.cmd.cd(root)
    _G.root = vim.fn.getcwd()
]]

---Sets up segment `x` from the Lua table source `fields`; `_G.git` is the design's `git` example with a stub,
---synchronous provider, since async providers arrive later.
local function setup(fields)
    child.lua(PRELUDE)
    child.lua(([[
        _G.git = {
            scope = 'win',
            key = function(ctx) return ctx.cwd end,
            on = { 'DirChanged', 'FocusGained', { 'User', pattern = 'GitHead' } },
            provider = function(ctx)
                table.insert(_G.runs, vim.fs.basename(ctx.cwd))
                return ' ' .. vim.fs.basename(ctx.cwd) .. ' '
            end,
        }
        require('seamline').setup { segments = { x = %s }, lines = { { left = { 'x' } } } }
    ]]):format(fields))
end

local function runs()
    return child.lua_get '_G.runs'
end

local function draw_all()
    H.flush(child)
    local texts = {}
    for _, win in ipairs(child.api.nvim_list_wins()) do
        texts[#texts + 1] = H.line(child, win).texts.x
    end
    return texts
end

local function root()
    return vim.fs.basename(child.lua_get '_G.root')
end

T['windows with the same key share one value'] = function()
    setup '_G.git'
    child.cmd 'split'
    child.cmd 'vsplit'
    eq(draw_all(), { ' ' .. root() .. ' ', ' ' .. root() .. ' ', ' ' .. root() .. ' ' })
    eq(runs(), { root() })
end

T['a new window with a known key draws at once'] = function()
    setup '_G.git'
    draw_all()
    child.cmd 'split'
    local win = child.api.nvim_get_current_win()
    eq(H.line(child, win).texts.x, ' ' .. root() .. ' ')
    eq(runs(), { root() })
end

T['lcd moves a window to another entry'] = function()
    setup '_G.git'
    child.cmd 'split'
    draw_all()
    child.cmd 'lcd a'
    H.flush(child)
    local here, other = child.api.nvim_get_current_win(), child.api.nvim_list_wins()[2]
    eq(H.line(child, here).texts.x, ' a ')
    eq(H.line(child, other).texts.x, ' ' .. root() .. ' ')
end

T['the git example runs once per directory'] = function()
    setup '_G.git'
    child.cmd 'split | lcd a | vsplit | wincmd j'
    child.cmd 'split | lcd b'
    for _ = 1, 3 do
        draw_all()
    end
    local seen = runs()
    table.sort(seen)
    -- `lcd` itself fires DirChanged, which invalidates every entry; count the runs after the windows settle.
    child.lua '_G.runs = {}'
    child.cmd 'doautocmd User GitHead'
    draw_all()
    seen = runs()
    table.sort(seen)
    local want = { 'a', 'b', root() }
    table.sort(want)
    eq(seen, want)
end

T['every event of a keyed segment invalidates all its entries'] = function()
    -- A buffer event would target its buffer, but a keyed entry belongs to no buffer.
    setup [[{
        key = function(ctx) return ctx.filetype end,
        on = 'TextChanged',
        provider = function(ctx) table.insert(_G.runs, ctx.filetype) return ' ' .. ctx.filetype .. ' ' end,
    }]]
    child.cmd 'edit a.one | setlocal filetype=one'
    child.cmd 'split b.two | setlocal filetype=two'
    draw_all()
    child.lua '_G.runs = {}'
    child.api.nvim_exec_autocmds('TextChanged', { buffer = child.api.nvim_get_current_buf() })
    draw_all()
    local seen = runs()
    table.sort(seen)
    eq(seen, { 'one', 'two' })
end

T['closing a window keeps keyed entries'] = function()
    setup '_G.git'
    child.cmd 'split | lcd a'
    draw_all()
    child.cmd 'close'
    local keys = child.lua 'return vim.tbl_map(vim.fs.basename, vim.tbl_keys(require("seamline.cache").entries("x")))'
    table.sort(keys)
    local want = { 'a', root() }
    table.sort(want)
    eq(keys, want)
end

-- A global segment keyed by `_G.k`, so a test can show any key it likes.
local NUMBERED = [[{
    scope = 'global',
    key = function() return _G.k end,
    on = { { 'User', pattern = 'Never' } },
    provider = function() table.insert(_G.runs, _G.k) return ' ' .. _G.k .. ' ' end,
}]]

local function show(k)
    child.lua('_G.k = ...', { k })
    return H.line(child).texts.x
end

T['the 65th key evicts the least recently displayed'] = function()
    setup(NUMBERED)
    for k = 1, 64 do
        show(k)
    end
    show(1) -- 1 is now the most recently displayed, so 2 is the oldest
    show(65)
    eq(child.lua_get 'vim.tbl_count(require("seamline.cache").entries("x"))', 64)
    child.lua '_G.runs = {}'
    eq({ show(1), show(64) }, { ' 1 ', ' 64 ' })
    eq(runs(), {})
    eq(show(2), ' 2 ')
    eq(runs(), { 2 })
end

T['a failing key hides its segment'] = MiniTest.new_set {
    parametrize = { { "error 'no key'", 'no key' }, { 'return {}', 'key must return a string or a number' } },
}
T['a failing key hides its segment']['once'] = function(body, message)
    setup(([[{
        scope = 'global',
        key = function() %s end,
        provider = function() table.insert(_G.runs, 1) return 'x' end,
    }]]):format(body))
    for _ = 1, 3 do
        eq(H.line(child).names, {})
    end
    H.flush(child)
    local notes = child.lua_get '_G.notes'
    eq(#notes, 1)
    H.expect_contains(notes[1].msg, message)
    eq(runs(), {})
end

return T
