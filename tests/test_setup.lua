local H = require 'tests.helpers'

local child = H.new_child()
local T = H.new_set({ 'Pipeline/Draw', 'Pipeline/Setup and reload' }, { hooks = H.child_hooks(child) })

-- The line `:h 'statusline'` gives as emulating Neovim's default statusline with 'ruler' set.
local DEFAULT_LINE = '%<%f %h%w%m%r%=%-14.(%l,%c%V%) %P'

T['setup installs the draw expression'] = function()
    child.lua [[require'seamline'.setup {}]]
    MiniTest.expect.equality(child.o.statusline, "%!v:lua.require'seamline'.draw()")
end

T['draw yields the default line'] = function()
    child.cmd 'edit foo.txt'
    child.lua [[require'seamline'.setup {}]]
    local drawn, default = unpack(child.lua(
        [[
        local win = vim.api.nvim_get_current_win()
        return {
            vim.api.nvim_eval_statusline(vim.o.statusline, { winid = win }),
            vim.api.nvim_eval_statusline(..., { winid = win }),
        }
        ]],
        { DEFAULT_LINE }
    ))
    MiniTest.expect.equality(drawn, default)
    MiniTest.expect.equality(vim.startswith(drawn.str, 'foo.txt'), true)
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

return T
