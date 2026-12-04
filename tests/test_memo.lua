local H = require 'tests.helpers'

local eq = MiniTest.expect.equality

local child = H.new_child()
local T = H.new_set({ 'Pipeline/Draw', 'Highlights/The group pool' }, { hooks = H.child_hooks(child) })

-- `_G.calls` counts provider runs, `fit` calls, layout solves and transition resolutions in the child, and
-- `_G.solved` lists the window of every solve.
local PRELUDE = [[
    vim.o.laststatus = 2
    _G.calls, _G.solved = { provider = 0, fit = 0, solve = 0, resolve = 0 }, {}
    local layout, transition = require 'seamline.layout', require 'seamline.transition'
    local solve, resolve = layout.solve, transition.resolve
    layout.solve = function(...)
        _G.calls.solve = _G.calls.solve + 1
        table.insert(_G.solved, vim.g.statusline_winid)
        return solve(...)
    end
    transition.resolve = function(...) _G.calls.resolve = _G.calls.resolve + 1 return resolve(...) end
    _G.adaptive = function(field)
        return {
            on = { { 'User', pattern = 'Change' } },
            provider = function(ctx)
                _G.calls.provider = _G.calls.provider + 1
                return field and vim.fs.basename(ctx[field]) or 'value'
            end,
            fit = function(value, _, width)
                _G.calls.fit = _G.calls.fit + 1
                return ' ' .. value:sub(1, math.max(1, width - 2)) .. ' '
            end,
            hl = { bg = '#434c5e' },
        }
    end
]]

---Sets up from Lua source: `segments` and `lines` fields of setup.
local function setup(body)
    child.lua(PRELUDE)
    child.lua('require("seamline").setup { ' .. body .. ' }')
    H.flush(child)
end

local function reset_calls()
    child.lua '_G.calls, _G.solved = { provider = 0, fit = 0, solve = 0, resolve = 0 }, {}'
end

local function calls()
    return child.lua_get '_G.calls'
end

---How many layouts window `win` went through since the last reset.
local function solves(win)
    return #vim.tbl_filter(function(w)
        return w == win
    end, child.lua_get '_G.solved')
end

local ONE = [[segments = { x = _G.adaptive 'name' }, lines = { { left = { 'x' } } }]]

T['an unchanged draw neither renders nor lays out'] = function()
    setup(ONE)
    local first = H.line(child)
    reset_calls()
    local second = H.line(child)
    eq(calls(), { provider = 0, fit = 0, solve = 0, resolve = 0 })
    eq(second.text, first.text)
end

T['a version change misses'] = function()
    setup(ONE)
    H.line(child)
    reset_calls()
    child.lua 'require("seamline").invalidate("x")'
    H.line(child)
    local c = calls()
    eq({ c.provider, c.solve }, { 1, 1 })
end

T['switching buffers misses although versions match'] = function()
    setup(ONE)
    child.cmd 'edit a.txt'
    H.line(child)
    child.cmd 'edit b.txt'
    H.line(child)
    -- Both entries now exist at the same version; going back must draw a's value again.
    reset_calls()
    child.cmd 'buffer a.txt'
    H.flush(child)
    eq(H.line(child).texts.x, ' a.txt ')
    eq(solves(child.api.nvim_get_current_win()) >= 1, true)
end

-- Neovim redraws statuslines on its own after window changes and scheduled redraws, so these count the layouts
-- each window went through from the change until the line is read, rather than in the read alone.
T["one window's change keeps another's memo"] = function()
    setup [[
        segments = { x = vim.tbl_extend('force', _G.adaptive(), { scope = 'win' }) },
        lines = { { left = { 'x' } } },
    ]]
    child.cmd 'split'
    local a, b = unpack(child.api.nvim_list_wins())
    H.line(child, a)
    H.line(child, b)
    reset_calls()
    child.lua('require("seamline").invalidate("x", ...)', { a })
    H.flush(child)
    H.line(child, b)
    H.line(child, a)
    eq({ solves(a), solves(b) }, { 1, 0 })
end

T['a budget change misses'] = function()
    setup(ONE)
    child.cmd 'vsplit'
    local win = child.api.nvim_get_current_win()
    H.line(child)
    reset_calls()
    child.cmd 'vertical resize 30'
    H.flush(child)
    local line = H.line(child)
    eq(solves(win) >= 1, true)
    eq(line.spans.budget, 30)
end

T['an active change misses'] = function()
    setup(ONE)
    child.cmd 'split'
    local other = child.api.nvim_list_wins()[2]
    H.line(child, other)
    reset_calls()
    child.cmd 'wincmd w'
    H.flush(child)
    H.line(child, other)
    eq(solves(other) >= 1, true)
end

T['volatile lines never hit'] = function()
    setup [[
        segments = { x = _G.adaptive 'name', v = { provider = function() return ' v ' end } },
        lines = { { left = { 'x', 'v' } } },
    ]]
    H.line(child)
    reset_calls()
    H.line(child)
    H.line(child)
    eq(calls().solve, 2)
end

T['a failing segment is tried again on the next draw'] = function()
    setup [[
        segments = {
            x = _G.adaptive 'name',
            bad = { on = { { 'User', pattern = 'Change' } }, provider = function() error 'boom' end },
        },
        lines = { { left = { 'x', 'bad' } } },
    ]]
    H.line(child)
    reset_calls()
    H.line(child)
    eq(calls().solve, 1)
end

T['a colour-scheme change drops memos'] = function()
    setup(ONE)
    H.line(child)
    reset_calls()
    child.cmd 'doautocmd ColorScheme'
    H.flush(child)
    H.line(child)
    eq(calls().solve >= 1, true)
end

T['a memo hit keeps the spans of its window'] = function()
    setup(ONE)
    child.o.laststatus = 3
    child.cmd 'split'
    local first = H.line(child)
    child.cmd 'wincmd w'
    reset_calls()
    local again = H.line(child)
    eq(calls().solve, 0)
    eq(again.spans, first.spans)
end

T['collection keeps memoised groups'] = function()
    setup(ONE)
    local before = H.line(child)
    -- Push the pool over its limit with styles nothing draws, then let the scheduled collection run.
    child.lua [[
        local hl = require 'seamline.hl'
        for i = 1, 300 do hl.group { fg = ('#%06x'):format(i) } end
    ]]
    H.line(child)
    H.flush(child)
    eq(child.lua_get 'require("seamline.hl").size()' < 300, true)
    reset_calls()
    local after = H.line(child)
    eq(calls().solve, 0)
    eq(after.cells, before.cells)
end

T['collection keeps the groups of a memo whose window closed'] = function()
    -- Under laststatus=3 one memo serves every window, so it outlives the window that drew it. The first window
    -- last drew an older value in other colours, the split draws the current one, and the split closes after its
    -- draw scheduled a collection, before the collection runs: only the memo still names the current colours.
    setup [[
        segments = {
            x = {
                scope = 'global',
                on = { { 'User', pattern = 'Change' } },
                provider = function() return _G.colour end,
                render = function(colour) return { { ' x ', bg = colour } } end,
            },
        },
        lines = { { left = { 'x' } } },
    ]]
    child.lua [[_G.colour = '#bf616a']]
    H.line(child)
    child.o.laststatus = 3
    child.cmd 'split'
    child.lua [[_G.colour = '#81a1c1' require('seamline').invalidate('x')]]
    H.flush(child)
    local before = H.line(child)
    eq(before.cells[1].bg, '#81a1c1')
    child.lua [[
        local hl = require 'seamline.hl'
        for i = 1, 300 do hl.group { fg = ('#%06x'):format(i) } end
        vim.api.nvim_eval_statusline(vim.o.statusline, {})
        vim.cmd 'close'
    ]]
    H.flush(child)
    reset_calls()
    local after = H.line(child)
    eq(calls().solve, 0)
    eq(after.cells, before.cells)
end

return T
