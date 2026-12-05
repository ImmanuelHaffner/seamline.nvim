local H = require 'tests.helpers'

local eq = MiniTest.expect.equality

local child = H.new_child()
local T = H.new_set({ 'Core segments', 'Segment specification' }, { hooks = H.child_hooks(child) })

-- `_G.root` is a project directory under the test process's temporary HOME, the child's working directory.
local PRELUDE = [[
    vim.o.laststatus = 2
    _G.notes = {}
    vim.notify = function(msg, level) table.insert(_G.notes, { msg = msg, level = level }) end
    _G.root = vim.env.HOME .. '/project'
    vim.fn.mkdir(_G.root .. '/src/deep/er', 'p')
    vim.cmd.cd(_G.root)
]]

---Sets up the core segment `name`, built with the options in the Lua table source `opts`, alone in a line.
local function setup(name, opts)
    child.lua(PRELUDE)
    child.lua(([[
        local S = require 'seamline.segments'
        require('seamline').setup { segments = { x = S.%s(%s) }, lines = { { left = { 'x' } } } }
    ]]):format(name, opts or ''))
    H.flush(child)
end

---What `x` shows in window `win`, after scheduled redraws ran; nil when hidden.
local function text(win)
    H.flush(child)
    return H.line(child, win).texts.x
end

local function cells_of(win)
    local line = H.line(child, win)
    local s = line.spans.segments[1]
    return vim.list_slice(line.cells, s.start + 1, s.start + s.width)
end

local function errors()
    return child.lua "return require('seamline.errors').list()"
end

T['mode reads its state'] = MiniTest.new_set {
    parametrize = {
        { {}, 'NORMAL' },
        { { 'i' }, 'INSERT' },
        { { 'v' }, 'VISUAL' },
        { { 'V' }, 'V-LINE' },
        { { '<C-v>' }, 'V-BLOCK' },
        { { 'R' }, 'REPLACE' },
        { { ':' }, 'COMMAND' },
    },
}
T['mode reads its state']['works'] = function(keys, name)
    setup 'mode'
    if #keys > 0 then
        child.type_keys(unpack(keys))
    end
    eq(text(), ' ' .. name .. ' ')
    local colors = child.lua_get "require('seamline.segments.mode').COLORS"
    eq(cells_of()[2].bg, colors[name])
end

T['mode colours and names can be overridden'] = function()
    setup('mode', [[{ names = { i = 'INS' }, colors = { INS = '#123456' } }]])
    child.type_keys 'i'
    eq(text(), ' INS ')
    eq(cells_of()[2].bg, '#123456')
end

T['cwd reads its state'] = function()
    setup 'cwd'
    eq(text(), ' ~/project ')
    child.cmd 'split'
    child.cmd 'lcd src'
    local wins = child.api.nvim_list_wins()
    eq({ text(wins[1]), text(wins[2]) }, { ' ~/project/src ', ' ~/project ' })
end

T['cwd shortens folders as width runs out'] = function()
    child.lua(PRELUDE)
    local fit = function(width)
        return child.lua(
            [[local S = require 'seamline.segments' return S.cwd().fit(_G.root .. '/src/deep/er', {}, ...)]],
            { width }
        )
    end
    eq(fit(100), ' ~/project/src/deep/er ')
    eq(fit(20), ' ~/p/src/deep/er ')
    eq(fit(16), ' ~/p/s/deep/er ')
    eq(fit(14), ' ~/p/s/d/er ')
    eq(fit(9), ' …/d/er ')
    eq(fit(0), ' …/er ')
end

T['file reads its state'] = MiniTest.new_set {
    parametrize = {
        { 'a named buffer', [[vim.cmd.edit 'src/main.txt']], ' ~/project/src/main.txt ' },
        {
            'a modified buffer',
            [[vim.cmd.edit 'a.txt' vim.api.nvim_buf_set_lines(0, 0, -1, false, { 'x' })]],
            ' ~/project/a.txt [+] ',
        },
        { 'a read-only buffer', [[vim.cmd.edit 'a.txt' vim.bo.readonly = true]], ' ~/project/a.txt [RO] ' },
        { 'an unmodifiable buffer', [[vim.bo.modifiable = false]], ' [No Name] [RO] ' },
        { 'a buffer without a name', '', ' [No Name] ' },
    },
}
T['file reads its state']['works'] = function(_, actions, expected)
    setup 'file'
    text()
    child.lua(actions)
    eq(text(), expected)
end

T['file keeps its markers when shortened'] = function()
    setup 'file'
    child.lua [[vim.cmd.edit 'src/deep/er/main.txt' vim.api.nvim_buf_set_lines(0, 0, -1, false, { 'x' })]]
    -- 19 cells besides the transition into the fill.
    child.o.columns = 20
    eq(text(), ' …/e/main.txt [+] ')
end

T['diagnostics read their state'] = function()
    setup 'diagnostics'
    eq(text(), nil)
    child.lua [[
        vim.api.nvim_set_hl(0, 'DiagnosticError', { fg = '#bf616a' })
        vim.api.nvim_set_hl(0, 'DiagnosticWarn', { fg = '#ebcb8b' })
        local ns = vim.api.nvim_create_namespace 'test'
        local function d(severity) return { lnum = 0, col = 0, message = 'm', severity = severity } end
        vim.diagnostic.set(ns, 0, { d(1), d(1), d(2) })
    ]]
    eq(text(), ' E2 W1 ')
    local cells = cells_of()
    eq({ cells[2].fg, cells[5].fg }, { '#bf616a', '#ebcb8b' })
end

T['diagnostics counts click through their severity'] = function()
    setup('diagnostics', [[{ on_click = { errors = function() _G.clicked = 'errors' end } }]])
    child.lua [[vim.diagnostic.set(vim.api.nvim_create_namespace 'test', 0, { { lnum = 0, col = 0, message = 'm', severity = 1 } })]]
    text()
    local str = child.lua_get "require('seamline').draw()"
    H.expect_contains(str, '@v:lua.SeamlineClick@')
end

---Stubs `vim.lsp.status` to consume `_G.status`, as Neovim's consumes progress messages.
local LSP = [[
    vim.lsp.status = function() local s = _G.status or '' _G.status = '' return s end
    _G.report = function(msg) _G.status = msg vim.api.nvim_exec_autocmds('LspProgress', {}) end
]]

T['lsp reads its state'] = function()
    child.lua "require('tests.clock').install()"
    setup 'lsp'
    child.lua(LSP)
    eq(text(), nil)
    child.lua "_G.report 'indexing'"
    eq(text(), ' ⠋ indexing ')
end

T['lsp ticks only while busy'] = function()
    child.lua "require('tests.clock').install()"
    setup 'lsp'
    child.lua(LSP)
    child.lua "_G.report 'indexing'"
    eq(text(), ' ⠋ indexing ')
    H.advance(child, 100)
    eq(text(), ' ⠙ indexing ')
    H.advance(child, 100)
    eq(text(), ' ⠹ indexing ')
    H.advance(child, 1000)
    eq(text(), nil)
    eq(child.lua "return require('tests.clock').active()", 0)
end

T['lsp shortens its message'] = function()
    local value = { message = 'indexing the workspace', frame = '⠋' }
    local fit = function(width)
        return child.lua('return require("seamline.segments").lsp().fit(...)', { value, {}, width })
    end
    eq(fit(100), ' ⠋ indexing the workspace ')
    eq(fit(12), ' ⠋ indexin… ')
    eq(fit(0), ' ⠋ ')
end

T['search reads its state'] = function()
    setup 'search'
    child.lua [[vim.api.nvim_buf_set_lines(0, 0, -1, false, { 'foo', 'bar', 'foo' })]]
    eq(text(), nil)
    child.type_keys '/foo<CR>'
    eq(text(), ' 2/2 ')
    child.type_keys 'n'
    eq(text(), ' 1/2 ')
end

T['search hides on an invalid pattern'] = function()
    setup 'search'
    child.lua [[vim.fn.setreg('/', [=[\(]=]) require('seamline').invalidate('x')]]
    eq(text(), nil)
    eq(errors(), {})
end

T['search shows only in the current window'] = function()
    setup 'search'
    child.lua [[vim.api.nvim_buf_set_lines(0, 0, -1, false, { 'foo' })]]
    child.cmd 'split'
    child.type_keys '/foo<CR>'
    local wins = child.api.nvim_list_wins()
    eq({ text(wins[1]), text(wins[2]) }, { ' 1/1 ', nil })
end

T['macro reads its state'] = function()
    setup 'macro'
    eq(text(), nil)
    child.type_keys('q', 'w')
    eq(text(), ' @w ')
    child.type_keys 'q'
    eq(text(), nil)
end

T['showcmd is a constant slot of %S'] = function()
    setup 'showcmd'
    local str = child.lua_get "require('seamline').draw()"
    H.expect_contains(str, '%-10.10(%S%)')
    eq(#H.line(child).spans.segments, 1)
    eq(H.line(child).spans.segments[1].width, 10)
end

T['cursor reads its state'] = MiniTest.new_set {
    parametrize = {
        { 'the position', {}, '3,5       ' },
        { 'a charwise selection', { 'v', 'll' }, '3,7 3C    ' },
        { 'a selection over lines', { 'v', 'j' }, '4,5 2L    ' },
        { 'a linewise selection', { 'V', 'j' }, '4,5 2L    ' },
        { 'a block selection', { '<C-v>', 'jl' }, '4,6 2x2   ' },
    },
}
T['cursor reads its state']['works'] = function(_, keys, expected)
    setup 'cursor'
    child.lua [[
        vim.api.nvim_buf_set_lines(0, 0, -1, false, { 'one', 'two', '\tthree', '\tfour' })
        vim.o.tabstop = 4
        vim.api.nvim_win_set_cursor(0, { 3, 1 })
    ]]
    if #keys > 0 then
        child.type_keys(unpack(keys))
    end
    eq(text(), expected)
end

T['cursor shows each window its own position'] = function()
    setup 'cursor'
    child.lua [[vim.api.nvim_buf_set_lines(0, 0, -1, false, { 'one', 'two' })]]
    child.cmd 'split'
    child.lua [[vim.api.nvim_win_set_cursor(0, { 2, 1 })]]
    local wins = child.api.nvim_list_wins()
    eq({ text(wins[1]), text(wins[2]) }, { '2,2       ', '1,1       ' })
end

T['percent reads its state'] = function()
    setup 'percent'
    child.lua [[
        vim.api.nvim_buf_set_lines(0, 0, -1, false, vim.fn['repeat']({ 'x' }, 100))
        vim.api.nvim_win_set_cursor(0, { 50, 0 })
    ]]
    eq(text(), ' 50%')
    child.lua [[vim.api.nvim_win_set_cursor(0, { 5, 0 })]]
    eq(text(), '  5%')
end

T['factories merge options over their defaults'] = function()
    local spec = child.lua [[
        local s = require('seamline.segments').cursor { priority = 60, on = { 'CursorMoved' } }
        return { s.priority, s.on, s.width, s.scope }
    ]]
    eq(spec, { 60, { 'CursorMoved' }, 10, 'win' })
end

T['every core segment is a valid specification'] = function()
    local errs = child.lua [[
        local S = require 'seamline.segments'
        local segments, names = {}, {}
        for _, name in ipairs { 'mode', 'cwd', 'file', 'diagnostics', 'lsp', 'search', 'macro', 'showcmd', 'cursor', 'percent' } do
            segments[name] = S[name]()
            names[#names + 1] = name
        end
        local _, errs = require('seamline.spec').normalize { segments = segments, lines = { { left = names } } }
        return errs
    ]]
    eq(errs, {})
end

return T
