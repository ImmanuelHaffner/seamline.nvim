local H = require 'tests.helpers'

local eq = MiniTest.expect.equality

local child = H.new_child()
local T = H.new_set({ 'Pipeline/Draw' }, { hooks = H.child_hooks(child) })

local STATUSLINE = "%!v:lua.require'seamline'.draw()"

-- A line for quickfix windows and terminals, `special`, and one for every other window, `plain`.
local function setup(override)
    child.lua(([[
        vim.o.laststatus = 2
        local function seg(text) return { on = { { 'User', pattern = 'Never' } }, provider = function() return text end } end
        require('seamline').setup {
            override_local = %s,
            segments = { special = seg ' special ', plain = seg ' plain ' },
            lines = {
                { when = function(ctx) return ctx.filetype == 'qf' or ctx.buftype == 'terminal' end, left = { 'special' } },
                { left = { 'plain' } },
            },
        }
    ]]):format(tostring(override)))
end

local function local_statusline(win)
    return child.lua('return vim.api.nvim_get_option_value("statusline", { scope = "local", win = ... })', { win })
end

local function copen()
    child.cmd 'copen'
    return child.api.nvim_get_current_win()
end

---Opens a terminal without a process. A TermOpen autocmd of the user's, created before setup, gives it its own
---statusline.
local function terminal()
    return child.lua [[
        vim.cmd 'vnew'
        vim.api.nvim_open_term(vim.api.nvim_get_current_buf(), {})
        return vim.api.nvim_get_current_win()
    ]]
end

local USER_TERMOPEN = [[
    vim.api.nvim_create_autocmd('TermOpen', { callback = function() vim.wo.statusline = 'TERM' end })
]]

T['local statuslines are respected by default'] = function()
    child.lua(USER_TERMOPEN)
    setup(false)
    local qf = copen()
    local value = local_statusline(qf)
    eq(value ~= '' and value ~= STATUSLINE, true)
    eq(child.lua_get 'vim.g.qf_disable_statusline', vim.NIL)
    eq(local_statusline(terminal()), 'TERM')
end

T['override takes over quickfix windows'] = function()
    setup(true)
    local qf = copen()
    eq(local_statusline(qf), '')
    eq(H.line(child, qf).names, { 'special' })
end

T['override takes over windows that set their own statusline before setup'] = function()
    child.lua [[vim.cmd 'copen' vim.wo.statusline = 'MINE']]
    local qf = child.api.nvim_get_current_win()
    setup(true)
    eq(local_statusline(qf), '')
end

T['override takes over terminals'] = function()
    child.lua(USER_TERMOPEN)
    setup(true)
    local term = terminal()
    eq(local_statusline(term), '')
    eq(H.line(child, term).names, { 'special' })
end

T['teardown restores the variable'] = function()
    setup(true)
    eq(child.lua_get 'vim.g.qf_disable_statusline', 1)
    setup(false)
    eq(child.lua_get 'vim.g.qf_disable_statusline', vim.NIL)
    child.lua 'vim.g.qf_disable_statusline = 0'
    setup(true)
    setup(true)
    eq(child.lua_get 'vim.g.qf_disable_statusline', 1)
    setup(false)
    eq(child.lua_get 'vim.g.qf_disable_statusline', 0)
end

T['teardown removes the takeover'] = function()
    setup(true)
    setup(false)
    local qf = copen()
    local value = local_statusline(qf)
    eq(value ~= '' and value ~= STATUSLINE, true)
end

return T
