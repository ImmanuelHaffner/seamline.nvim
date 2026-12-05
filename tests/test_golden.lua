local H = require 'tests.helpers'

local child = H.new_child()
local T = H.new_set({ 'Core segments', 'Transitions', 'Layout/Priorities' }, {
    hooks = {
        pre_case = function()
            H.skip_unless_golden()
            child.restart { '-u', H.root .. '/tests/child_init.lua' }
        end,
        post_once = child.stop,
    },
})

-- A representative line of core segments, over a buffer in a project under the temporary HOME, with two
-- diagnostics; inactive windows draw a dimmed line. Four lines: a buffer line, the statusline, the command line.
local SETUP = [[
    vim.o.lines, vim.o.columns = 4, ...
    vim.o.laststatus = 2
    vim.o.cmdheight = 1
    vim.o.showmode = false
    vim.o.ruler = false
    vim.api.nvim_set_hl(0, 'StatusLine', { fg = '#d8dee9', bg = '#3b4252' })
    vim.api.nvim_set_hl(0, 'DiagnosticError', { fg = '#bf616a' })
    vim.api.nvim_set_hl(0, 'DiagnosticWarn', { fg = '#ebcb8b' })
    local root = vim.env.HOME .. '/project/src/seamline'
    vim.fn.mkdir(root, 'p')
    vim.cmd.cd(root)
    vim.cmd.edit 'main.txt'
    vim.api.nvim_buf_set_lines(0, 0, -1, false, { 'hello', 'world' })
    vim.diagnostic.config { signs = false, virtual_text = false, underline = false }
    local ns = vim.api.nvim_create_namespace 'golden'
    local function d(severity) return { lnum = 0, col = 0, message = 'm', severity = severity } end
    vim.diagnostic.set(ns, 0, { d(1), d(2), d(2) })

    local S = require 'seamline.segments'
    local dim = { fg = '#7b88a1', bg = '#2e3440', force = true }
    require('seamline').setup {
        segments = {
            mode = S.mode(),
            cwd = S.cwd { hl = { bg = '#4c566a' }, priority = 60, shrink = 30 },
            file = S.file { hl = { bg = '#434c5e' }, priority = 70, shrink = 40 },
            diagnostics = S.diagnostics { hl = { bg = '#3b4252' }, priority = 50 },
            cursor = S.cursor { hl = { bg = '#5e81ac', fg = '#eceff4' }, priority = 80 },
            percent = S.percent { hl = { bg = '#81a1c1', fg = '#2e3440' }, priority = 20 },
        },
        lines = {
            { when = function(ctx) return not ctx.active end, left = { { 'file', hl = dim } }, right = { { 'cursor', hl = dim } } },
            { left = { 'mode', 'cwd', 'file' }, center = { 'diagnostics' }, right = { 'cursor', 'percent' } },
        },
    }
    vim.cmd 'redraw!'
]]

local function golden(columns)
    child.lua(SETUP, { columns })
    child.cmd 'redraw!'
    H.expect_screenshot(child)
end

T['golden line at 120 columns'] = function()
    golden(120)
end

T['golden line at 80 columns'] = function()
    golden(80)
end

T['golden line at 50 columns'] = function()
    golden(50)
end

T['golden inactive window under laststatus=2'] = function()
    child.lua(SETUP, { 80 })
    child.lua [[vim.o.lines = 6 vim.cmd 'split' vim.cmd 'wincmd j' vim.cmd 'redraw!']]
    H.expect_screenshot(child)
end

return T
