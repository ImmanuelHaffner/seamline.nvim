local H = require 'tests.helpers'

local child = H.new_child()
local T = H.new_set({ 'Pipeline/Draw', 'Pipeline/Setup and reload' }, { hooks = H.child_hooks(child) })

T['setup installs the draw expression'] = function()
    child.lua [[require'seamline'.setup {}]]
    MiniTest.expect.equality(child.o.statusline, "%!v:lua.require'seamline'.draw()")
end

T['a configuration without lines draws nothing'] = function()
    child.cmd 'edit foo.txt'
    child.lua [[require'seamline'.setup {}]]
    MiniTest.expect.equality(child.lua_get 'vim.api.nvim_eval_statusline(vim.o.statusline, {}).str', '')
end

---Records the child's notifications in `_G.notes`.
local function capture_notify()
    child.lua [[
        _G.notes = {}
        vim.notify = function(msg, level) table.insert(_G.notes, { msg = msg, level = level }) end
    ]]
end

local function drawn_line()
    return child.lua_get [[vim.api.nvim_eval_statusline(vim.o.statusline, {}).str]]
end

T['an invalid setup keeps the previous line'] = function()
    capture_notify()
    child.lua [[
        require'seamline'.setup { segments = { x = { provider = function() end } }, lines = { { left = { 'x' } } } }
    ]]
    local statusline, line = child.o.statusline, drawn_line()
    child.lua [[require'seamline'.setup { segments = { x = { provider = function() end, shrink = 99 } } }]]
    MiniTest.expect.equality({ child.o.statusline, drawn_line() }, { statusline, line })
    local notes = child.lua_get '_G.notes'
    MiniTest.expect.equality(#notes, 1)
    MiniTest.expect.equality(notes[1].level, child.lua_get 'vim.log.levels.ERROR')
    H.expect_contains(notes[1].msg, 'segments.x.shrink: must not exceed priority (50)')
end

T['an invalid first setup changes nothing'] = function()
    capture_notify()
    child.o.statusline = 'mine'
    child.lua [[require'seamline'.setup { lines = { { left = { 'nope' } } } }]]
    MiniTest.expect.equality(child.o.statusline, 'mine')
    MiniTest.expect.equality(#child.lua_get '_G.notes', 1)
end

-- Reload. Each configuration draws one segment; `_G.notes` records notifications.
local function config(name, text, bg, extra)
    return ([[
        require'seamline'.setup {
            segments = { %s = { provider = function() %s end, hl = { bg = '%s' } } },
            lines = { { left = { '%s' } } },
        }
    ]]):format(name, extra or ('return ' .. vim.inspect(text)), bg, name)
end

local function notes()
    H.flush(child)
    return child.lua_get '_G.notes'
end

T['a second setup draws the new configuration'] = function()
    capture_notify()
    child.lua(config('first', ' one ', '#bf616a'))
    MiniTest.expect.equality(H.line(child).names, { 'first' })
    child.lua(config('second', ' two ', '#81a1c1'))
    local line = H.line(child)
    MiniTest.expect.equality({ line.names, line.texts.second, line.cells[1].bg }, { { 'second' }, ' two ', '#81a1c1' })
    MiniTest.expect.equality(notes(), {})
end

T['repeated setup does not accumulate autocmds'] = function()
    local count = [[return #vim.api.nvim_get_autocmds { group = 'Seamline' }]]
    child.lua(config('x', ' x ', '#bf616a'))
    local once = child.lua(count)
    for _ = 1, 10 do
        child.lua(config('x', ' x ', '#bf616a'))
    end
    MiniTest.expect.equality(child.lua(count), once)
    MiniTest.expect.equality(once > 0, true)
end

T['setup clears highlight groups it created'] = function()
    child.lua(config('first', ' one ', '#bf616a'))
    H.line(child)
    child.lua(config('second', ' two ', '#81a1c1'))
    H.line(child)
    local backgrounds = child.lua [[
        local seen = {}
        for n = 1, 100 do
            local bg = vim.api.nvim_get_hl(0, { name = 'Seamline' .. n }).bg
            if bg then seen[#seen + 1] = ('#%06x'):format(bg) end
        end
        return seen
    ]]
    MiniTest.expect.equality(vim.list_contains(backgrounds, '#81a1c1'), true)
    MiniTest.expect.equality(vim.list_contains(backgrounds, '#bf616a'), false)
end

T['errors reset with setup'] = function()
    capture_notify()
    local failing = config('x', nil, '#bf616a', "error 'boom'")
    local count = 'require("seamline.errors").list()[1].count'
    child.lua(failing)
    for _ = 1, 5 do
        H.line(child)
    end
    MiniTest.expect.equality(#notes(), 1)
    local before = child.lua_get(count)
    child.lua(failing)
    H.line(child)
    MiniTest.expect.equality(#notes(), 2)
    MiniTest.expect.equality(child.lua_get(count) < before, true)
end

T['invalid setup keeps the running configuration'] = function()
    capture_notify()
    child.lua(config('x', ' x ', '#bf616a'))
    child.lua [[require'seamline'.setup { lines = { { left = { 'missing' } } } }]]
    local line = H.line(child)
    MiniTest.expect.equality({ line.names, line.texts.x, line.cells[1].bg }, { { 'x' }, ' x ', '#bf616a' })
    MiniTest.expect.equality(#notes(), 1)
end

return T
