local H = require 'tests.helpers'

local child = H.new_child()
local T = H.new_set({ 'Pipeline/Draw' }, { hooks = H.child_hooks(child) })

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

return T
