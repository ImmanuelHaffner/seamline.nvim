local H = require 'tests.helpers'

local eq = MiniTest.expect.equality

local child = H.new_child()
local T = H.new_set({ 'Clicks', 'Errors' }, { hooks = H.child_hooks(child) })

-- `_G.clicked` records every handler call as `{ handler, value, ctx, click }`; `_G.handler(name)` makes a handler
-- that records under `name`. `_G.notes` records notifications.
local PRELUDE = [[
    vim.o.laststatus = 2
    _G.clicked, _G.notes = {}, {}
    vim.notify = function(msg, level) table.insert(_G.notes, { msg = msg, level = level }) end
    _G.handler = function(name)
        return function(value, ctx, click)
            table.insert(_G.clicked, { name, value, ctx, click })
        end
    end
    _G.c = { a = '#5e81ac', b = '#a3be8c', c = '#bf616a' }
]]

---Sets up from the Lua source of setup's fields.
local function setup(body)
    child.lua(PRELUDE)
    child.lua('require("seamline").setup { ' .. body .. ' }')
    H.flush(child)
end

local function clicked()
    return child.lua_get '_G.clicked'
end

---Clicks column `col` of window `win`'s statusline, after Neovim has drawn it.
local function click(win, col, button, mods)
    child.cmd 'redraw!'
    local row = child.api.nvim_win_get_position(win)[1] + child.api.nvim_win_get_height(win)
    child.api.nvim_input_mouse(button or 'left', 'press', mods or '', 0, row, col)
    child.api.nvim_input_mouse(button or 'left', 'release', mods or '', 0, row, col)
    H.flush(child)
end

---The 0-based column of the first cell of segment `name` in window `win`'s line.
local function column(win, name)
    for _, s in ipairs(H.line(child, win).spans.segments) do
        if s.name == name then
            return s.start
        end
    end
end

local SEGMENTS = [[
    segments = {
        x = {
            scope = 'win',
            on = { { 'User', pattern = 'Never' } },
            provider = function(ctx) return ' x' .. ctx.win .. ' ' end,
            hl = { bg = c.a },
            on_click = _G.handler 'x',
        },
        y = { on = { { 'User', pattern = 'Never' } }, provider = function() return ' y ' end, hl = { bg = c.b } },
    },
]]

T['clicking a segment calls its handler with its value'] = function()
    setup(SEGMENTS .. [[lines = { { left = { 'x', 'y' } } }]])
    local win = child.api.nvim_get_current_win()
    click(win, column(win, 'x') + 1)
    local calls = clicked()
    eq(#calls, 1)
    eq({ calls[1][1], calls[1][2], calls[1][3].win }, { 'x', (' x%d '):format(win), win })
end

T['a segment without a handler is not clickable'] = function()
    setup(SEGMENTS .. [[lines = { { left = { 'x', 'y' } } }]])
    local win = child.api.nvim_get_current_win()
    click(win, column(win, 'y') + 1)
    eq(clicked(), {})
end

T['named chunks dispatch to their handler'] = function()
    -- The diagnostics example of the design, with counts as the value.
    setup [[
        segments = {
            diagnostics = {
                on = { { 'User', pattern = 'Never' } },
                provider = function() return { errors = 2, warnings = 5 } end,
                render = function(d)
                    return { { ' ' .. d.errors .. ' ', click = 'errors' }, { ' ' .. d.warnings .. ' ', click = 'warnings' } }
                end,
                hl = { bg = c.a },
                on_click = { errors = _G.handler 'errors', warnings = _G.handler 'warnings' },
            },
        },
        lines = { { left = { 'diagnostics' } } },
    ]]
    local win = child.api.nvim_get_current_win()
    local start = column(win, 'diagnostics')
    click(win, start + 1)
    click(win, start + 4)
    local calls = clicked()
    eq({ calls[1][1], calls[2][1] }, { 'errors', 'warnings' })
    eq(calls[1][2], { errors = 2, warnings = 5 })
end

T['transitions are not clickable'] = function()
    setup(SEGMENTS .. [[lines = { { left = { 'x', 'y' } } }]])
    local win = child.api.nvim_get_current_win()
    local line = H.line(child, win)
    local tr = line.spans.transitions[1]
    eq(line.spans.segments[tr.left].name, 'x')
    click(win, tr.start)
    eq(clicked(), {})
end

T['buttons and modifiers are decoded'] = function()
    setup(SEGMENTS .. [[lines = { { left = { 'x' } } }]])
    local win = child.api.nvim_get_current_win()
    click(win, column(win, 'x') + 1, 'right', 'S')
    local c = clicked()[1][4]
    eq(c, { button = 'r', clicks = 1, shift = true, ctrl = false, alt = false, meta = false, win = win })
end

T['the clicked window is identified'] = function()
    setup(SEGMENTS .. [[lines = { { left = { 'x' } } }]])
    local below = child.api.nvim_get_current_win()
    child.cmd 'split'
    click(below, column(below, 'x') + 1)
    local calls = clicked()
    eq({ calls[1][2], calls[1][3].win, calls[1][4].win }, { (' x%d '):format(below), below, below })
end

T['per-line on_click overrides'] = function()
    setup(SEGMENTS .. [[lines = {
        { when = function(ctx) return not ctx.active end, left = { { 'x', on_click = _G.handler 'inactive' } } },
        { left = { 'x' } },
    }]])
    local below = child.api.nvim_get_current_win()
    child.cmd 'split'
    local above = child.api.nvim_get_current_win()
    click(below, column(below, 'x') + 1)
    child.api.nvim_set_current_win(above)
    click(above, column(above, 'x') + 1)
    local calls = clicked()
    eq({ calls[1][1], calls[#calls][1] }, { 'inactive', 'x' })
end

T['a failing handler notifies every time'] = function()
    setup [[
        segments = {
            x = { on = { { 'User', pattern = 'Never' } }, provider = function() return ' x ' end, on_click = function() error 'clicked wrong' end },
        },
        lines = { { left = { 'x' } } },
    ]]
    local win = child.api.nvim_get_current_win()
    click(win, column(win, 'x') + 1)
    click(win, column(win, 'x') + 1)
    local notes = child.lua_get '_G.notes'
    eq(#notes, 2)
    H.expect_contains(notes[2].msg, 'clicked wrong')
end

T['repeated setup reassigns ids'] = function()
    setup(SEGMENTS .. [[lines = { { left = { 'x' } } }]])
    child.lua [[
        require('seamline').setup {
            segments = {
                z = { on = { { 'User', pattern = 'Never' } }, provider = function() return ' z ' end, on_click = _G.handler 'z' },
            },
            lines = { { left = { 'z' } } },
        }
    ]]
    local win = child.api.nvim_get_current_win()
    click(win, column(win, 'z') + 1)
    local calls = clicked()
    eq(#calls, 1)
    eq(calls[1][1], 'z')
end

T['a clickable slot is clickable across its padding'] = function()
    setup [[
        segments = {
            x = { on = { { 'User', pattern = 'Never' } }, width = 10, provider = function() return 'x' end, on_click = _G.handler 'x' },
        },
        lines = { { left = { 'x' } } },
    ]]
    local win = child.api.nvim_get_current_win()
    click(win, column(win, 'x') + 8)
    eq(#clicked(), 1)
end

T['click markers never change a line'] = function()
    local body = SEGMENTS .. [[lines = { { left = { 'x', 'y' }, right = { 'x' } } }]]
    setup(body)
    local with = H.line(child).cells
    -- The same configuration without handlers.
    child.lua '_G.handler = function() return nil end'
    child.lua('require("seamline").setup { ' .. body .. ' }')
    eq(H.line(child).cells, with)
end

return T
