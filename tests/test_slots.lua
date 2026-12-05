local H = require 'tests.helpers'

local eq = MiniTest.expect.equality

local child = H.new_child()
local T = H.new_set({ 'Segment specification/Slots', 'Pipeline/Draw' }, { hooks = H.child_hooks(child) })

-- A line of an adaptive `name`, the slot `cursor` showing `_G.cursor`, and a fixed `pct`. `_G.calls` counts layout
-- solves and `name`'s fit calls. With laststatus=0 Neovim draws no statusline of its own, so only the draws a case
-- makes count. `_G.notes` records notifications.
local PRELUDE = [[
    vim.o.laststatus = 0
    _G.notes = {}
    vim.notify = function(msg, level) table.insert(_G.notes, { msg = msg, level = level }) end
    _G.calls = { solve = 0, fit = 0, cursor = 0 }
    local layout = require 'seamline.layout'
    local solve = layout.solve
    layout.solve = function(...) _G.calls.solve = _G.calls.solve + 1 return solve(...) end
    _G.cursor = '1,1'
    _G.segments = {
        name = {
            on = { { 'User', pattern = 'Never' } },
            provider = function() return 'seamline' end,
            fit = function(v, _, width) _G.calls.fit = _G.calls.fit + 1 return ' ' .. v:sub(1, math.max(1, width - 2)) .. ' ' end,
            hl = { bg = '#434c5e' },
        },
        cursor = {
            on = { { 'User', pattern = 'Cursor' } },
            width = 10,
            provider = function() _G.calls.cursor = _G.calls.cursor + 1 return _G.cursor end,
            hl = { bg = '#5e81ac' },
        },
        pct = { on = { { 'User', pattern = 'Never' } }, provider = function() return ' 50% ' end, hl = { bg = '#4c566a' } },
    }
]]

---Sets up the line after applying the Lua statements `body` to `_G.segments`.
local function setup(body)
    child.lua(PRELUDE)
    child.lua(body or '')
    child.lua [[require('seamline').setup { segments = _G.segments, lines = { { left = { 'name' }, right = { 'cursor', 'pct' } } } }]]
end

local function reset_calls()
    child.lua '_G.calls = { solve = 0, fit = 0, cursor = 0 }'
end

local function calls()
    return child.lua_get '_G.calls'
end

---Sets the cursor slot's value and invalidates it.
local function move(value)
    child.lua('_G.cursor = ... require("seamline").invalidate("cursor")', { value })
end

---The statusline string a draw returns.
local function draw_str()
    return child.lua_get "require('seamline').draw()"
end

---The string a full draw returns now: a colour-scheme change drops every memo.
local function full_str()
    child.cmd 'doautocmd ColorScheme'
    return draw_str()
end

local function span(line, name)
    for _, s in ipairs(line.spans.segments) do
        if s.name == name then
            return s
        end
    end
end

T['a slot keeps its width'] = function()
    setup()
    local line = H.line(child)
    eq({ line.texts.cursor, span(line, 'cursor').width }, { '1,1       ', 10 })
    move '1234,56'
    line = H.line(child)
    eq({ line.texts.cursor, span(line, 'cursor').width }, { '1234,56   ', 10 })
end

T['right alignment pads on the left'] = function()
    setup '_G.segments.cursor.align = "right"'
    eq(H.line(child).texts.cursor, '       1,1')
end

T['raw items size themselves in a slot'] = function()
    -- An expression item, whose width seamline would have to evaluate to know.
    setup [[_G.segments.cursor.render = function() return { { raw = '%{repeat("x", 4)}' } } end]]
    eq(H.line(child).texts.cursor, 'xxxx      ')
end

T['padding takes the colours of the chunk beside it'] = function()
    setup '_G.segments.cursor.render = function(v) return { { v, bg = "#bf616a" } } end'
    local line = H.line(child)
    local s = span(line, 'cursor')
    for col = s.start + 1, s.start + s.width do
        eq(line.cells[col].bg, '#bf616a')
    end
end

T['a slot change splices without layout'] = function()
    setup()
    draw_str()
    reset_calls()
    move '1234,56'
    local spliced = draw_str()
    eq(calls(), { solve = 0, fit = 0, cursor = 1 })
    H.expect_contains(spliced, '1234,56')
    eq(spliced, full_str())
    eq(H.line(child).texts.cursor, '1234,56   ')
end

T['a background change falls back to a full draw'] = function()
    setup [[_G.segments.cursor.hl = function(v) return { bg = v == '1,1' and '#5e81ac' or '#a3be8c' } end]]
    draw_str()
    reset_calls()
    move '2,1'
    local str = draw_str()
    eq(calls().solve, 1)
    eq(str, full_str())
    local line = H.line(child)
    eq(line.cells[span(line, 'cursor').start + 1].bg, '#a3be8c')
end

T['hiding a slot falls back to a full draw'] = function()
    setup()
    local before = #H.line(child).spans.transitions
    reset_calls()
    child.lua '_G.cursor = nil require("seamline").invalidate("cursor")'
    local line = H.line(child)
    eq(calls().solve, 1)
    eq(line.names, { 'name', 'pct' })
    eq(#line.spans.transitions, before - 1)
end

T['a volatile slot keeps its line memoised'] = function()
    -- Without `on`, the slot reads `_G.cursor` on every draw, unannounced.
    setup '_G.segments.cursor.on = nil'
    draw_str()
    reset_calls()
    local strs = {}
    for i = 1, 3 do
        child.lua('_G.cursor = ...', { i .. ',1' })
        strs[i] = draw_str()
    end
    eq(calls(), { solve = 0, fit = 0, cursor = 3 })
    H.expect_contains(strs[3], '3,1')
    eq(strs[3], full_str())
end

T['variants in a slot are rejected'] = function()
    setup '_G.segments.cursor.render = function(v) return { variants = { v } } end'
    local line = H.line(child)
    H.flush(child)
    eq(line.names, { 'name', 'pct' })
    H.expect_contains(child.lua_get '_G.notes[1].msg', 'segment cursor: a slot has one width')
end

return T
