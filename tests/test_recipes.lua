local H = require 'tests.helpers'

local eq = MiniTest.expect.equality

local child = H.new_child()
local T = H.new_set({}, { hooks = H.child_hooks(child) })

local SEGMENTS = {
    'clock',
    'encoding',
    'filetype',
    'git_status',
    'gitsigns',
    'indent',
    'lazy_updates',
    'lsp_clients',
    'mode_compact',
    'options',
    'remote',
    'scrollbar',
    'words',
}
local LINES = { 'bubbles', 'global', 'minimal', 'powerline', 'slanted' }

-- Prepares the child: notifications are collected, filetype plugins are off since a test child loads no treesitter
-- parsers, and `vim.system` fails at once, so a recipe that runs `git` spawns nothing.
local PREPARE = [[
    vim.o.laststatus = 2
    vim.cmd 'filetype plugin indent off'
    _G.notes = {}
    vim.notify = function(msg) table.insert(_G.notes, msg) end
    vim.system = function(_, _, on_exit)
        on_exit { code = 128, stdout = '', stderr = 'not a git repository' }
        return { kill = function() end }
    end
    local root = ...
    _G.recipe = function(path) return dofile(root .. '/recipes/' .. path .. '.lua') end
]]

local function prepare(lua)
    child.lua(PREPARE, { H.root })
    if lua then
        child.lua(lua)
    end
end

---Sets up a line of segment recipe `name` alone, after running `lua` in the child.
local function segment(name, lua)
    prepare(lua)
    child.lua(
        [[local name = ... require('seamline').setup { segments = { [name] = recipe('segments/' .. name) }, lines = { { left = { name } } } }]],
        { name }
    )
end

local function text(name)
    return H.line(child).texts[name]
end

local function expect_no_errors()
    H.flush(child)
    eq(child.lua_get '_G.notes', {})
    eq(child.lua_get "require('seamline.errors').list()", {})
end

local function sorted_names(dir)
    local names = {}
    for _, file in ipairs(vim.fn.readdir(H.root .. '/recipes/' .. dir)) do
        names[#names + 1] = file:match '^(.*)%.lua$'
    end
    table.sort(names)
    return names
end

T['every recipe is tested'] = function()
    eq(sorted_names 'segments', SEGMENTS)
    local lines = sorted_names 'lines'
    eq(lines, vim.list_extend(vim.list_extend({}, LINES), { 'special' }))
end

local function read(path)
    local f = assert(io.open(H.root .. '/' .. path))
    local text = f:read '*a'
    f:close()
    return text
end

T['the recipes README shows and links every recipe'] = function()
    local readme = read 'recipes/README.md'
    for _, kind in ipairs { 'segments', 'lines' } do
        for _, name in ipairs(sorted_names(kind)) do
            H.expect_contains(readme, ('(%s/%s.lua)'):format(kind, name))
            H.expect_contains(readme, ('images/%s/%s.svg'):format(kind, name))
        end
    end
end

T['the top-level README links every recipe'] = function()
    local readme = read 'README.md'
    for _, kind in ipairs { 'segments', 'lines' } do
        for _, name in ipairs(sorted_names(kind)) do
            H.expect_contains(readme, ('(recipes/%s/%s.lua)'):format(kind, name))
        end
    end
end

T['every segment recipe sets up and draws without errors'] = function()
    prepare()
    for _, name in ipairs(SEGMENTS) do
        child.lua(
            [[local name = ... require('seamline').setup { segments = { [name] = recipe('segments/' .. name), filler = { on = {}, provider = function() return 'x' end } }, lines = { { left = { name, 'filler' } } } }]],
            { name }
        )
        H.line(child)
        expect_no_errors()
    end
end

T['segments'] = MiniTest.new_set()

T['segments']['encoding shows only an unusual encoding and line endings'] = function()
    segment 'encoding'
    eq(text 'encoding', nil)
    child.cmd 'setlocal fileencoding=latin1 fileformat=dos'
    eq(text 'encoding', ' latin1 · dos ')
end

T['segments']['filetype shows the devicon when the plugin is installed'] = function()
    segment(
        'filetype',
        [[
        package.loaded['nvim-web-devicons'] = {
            get_icon_color_by_filetype = function(ft) return '*', '#51a0cf' end,
        }
    ]]
    )
    child.cmd 'setlocal filetype=lua'
    eq(text 'filetype', ' * lua ')
end

T['segments']['filetype shows the name alone without devicons'] = function()
    segment('filetype', "package.loaded['nvim-web-devicons'] = nil package.preload['nvim-web-devicons'] = error")
    child.cmd 'setlocal filetype=lua'
    eq(text 'filetype', ' lua ')
end

T['segments']['indent names the indent, and a narrow window shows its symbol'] = function()
    segment 'indent'
    child.cmd 'setlocal expandtab shiftwidth=2'
    eq(text 'indent', ' Spaces: 2 ')
    child.cmd 'vsplit'
    child.api.nvim_win_set_width(0, 6)
    eq(text 'indent', ' ␣2 ')
end

T['segments']['options flags the window options that are set'] = function()
    segment 'options'
    eq(text 'options', ' wrap ')
    child.cmd 'setlocal nowrap'
    eq(text 'options', nil)
    child.cmd 'setlocal list'
    eq(text 'options', ' list ')
end

T['segments']['gitsigns refreshes the buffer gitsigns announces'] = function()
    segment 'gitsigns'
    eq(text 'gitsigns', nil)
    child.lua [[
        vim.b.gitsigns_status_dict = { added = 3, changed = 1, removed = 2, head = 'main' }
        vim.api.nvim_exec_autocmds('User', { pattern = 'GitSignsUpdate', data = { buffer = vim.api.nvim_get_current_buf() } })
    ]]
    eq(text 'gitsigns', ' +3 ~1 -2 ')
end

T['segments']['git_status counts staged, modified and untracked files'] = function()
    segment(
        'git_status',
        [[
        vim.system = function(cmd, _, on_exit)
            _G.cmd = cmd
            on_exit { code = 0, stdout = 'M  a\n M b\nMM c\n?? d\n' }
            return { kill = function() end }
        end
    ]]
    )
    H.line(child)
    H.flush(child)
    H.flush(child)
    eq(text 'git_status', ' +2 ~2 ?1 ')
    eq(child.lua_get '_G.cmd', { 'git', '--no-optional-locks', 'status', '--porcelain' })
end

T['segments']['scrollbar fills as the cursor moves down'] = function()
    segment 'scrollbar'
    child.api.nvim_buf_set_lines(0, 0, -1, false, { '1', '2', '3', '4', '5', '6', '7', '8', '9' })
    eq(text 'scrollbar', ' ▁▁ ')
    child.type_keys 'G'
    eq(text 'scrollbar', ' ██ ')
end

T['segments']['words counts the words of prose buffers'] = function()
    segment('words', "require('tests.clock').install()")
    child.api.nvim_buf_set_lines(0, 0, -1, false, { 'one two three', '', 'four' })
    child.cmd 'setlocal filetype=markdown'
    -- Within the throttle's period the change is applied once the period ends.
    H.advance(child, 500)
    eq(text 'words', ' 4 words ')
    child.cmd 'enew'
    child.api.nvim_buf_set_lines(0, 0, -1, false, { 'one two three' })
    eq(text 'words', nil)
end

T['segments']['lazy_updates shows the count once the checker has run'] = function()
    segment(
        'lazy_updates',
        [[
        package.loaded['lazy.status'] = { updates = function() return '\u{f01a7}5' end }
    ]]
    )
    eq(text 'lazy_updates', nil)
    child.lua [[
        package.loaded['lazy.manage.checker'] = {}
        vim.api.nvim_exec_autocmds('User', { pattern = 'LazyCheck' })
    ]]
    eq(text 'lazy_updates', ' ⇡5 updates ')
end

T['segments']['remote shows the host over SSH'] = function()
    segment('remote', "vim.env.SSH_CONNECTION = '10.0.0.1 22 10.0.0.2 22'")
    eq(text 'remote', ' ssh ' .. child.fn.hostname() .. ' ')
end

T['segments']['clock shows the time and ticks at the next minute'] = function()
    segment 'clock'
    eq(text('clock'):match '^ %d%d:%d%d $' ~= nil, true)
    local every = child.lua "return recipe('segments/clock').every()"
    eq(every > 0 and every <= 60000 and every % 1000 == 0, true)
end

T['segments']['mode_compact abbreviates the mode in a narrow window'] = function()
    segment 'mode_compact'
    eq(text 'mode_compact', ' NORMAL ')
    child.cmd 'vsplit'
    child.api.nvim_win_set_width(0, 5)
    eq(text 'mode_compact', ' N ')
end

T['lines'] = MiniTest.new_set { parametrize = vim.tbl_map(function(l)
    return { l }
end, LINES) }

T['lines']['draws seamlessly at every width'] = function(name)
    prepare()
    child.lua("require('seamline').setup(recipe('lines/' .. ...))", { name })
    for _, columns in ipairs { 160, 80, 40, 20 } do
        child.o.columns = columns
        local line = H.line(child)
        eq(vim.list_contains(line.names, 'mode'), true)
    end
    child.cmd 'split'
    H.line(child, child.fn.win_getid(2))
    expect_no_errors()
end

T['special lines draw their windows once merged as documented'] = function()
    prepare [[
        local opts = recipe 'lines/powerline'
        local special = recipe 'lines/special'
        opts.segments = vim.tbl_extend('error', opts.segments, special.segments)
        opts.lines = vim.list_extend(vim.list_extend({}, special.lines), opts.lines)
        opts.override_local = true
        require('seamline').setup(opts)
    ]]
    eq(vim.list_contains(H.line(child).names, 'mode'), true)

    child.cmd 'enew | setlocal filetype=neo-tree'
    eq(H.line(child).names, { 'tree' })

    child.cmd 'enew | file oil:///tmp/project/ | setlocal filetype=oil'
    eq(H.line(child).texts.oil, ' OIL  /tmp/project/ ')

    child.cmd 'enew | file seamline.txt | setlocal buftype=help'
    eq(H.line(child).texts.help, ' HELP  seamline ')

    child.lua [[
        local buf = vim.api.nvim_create_buf(true, false)
        vim.api.nvim_open_term(buf, {})
        vim.api.nvim_win_set_buf(0, buf)
    ]]
    eq(H.line(child).names, { 'terminal' })

    child.lua [[
        vim.cmd 'enew'
        vim.fn.setqflist({}, ' ', { title = 'TODOs', items = { { filename = 'a', lnum = 1, text = 'x' } } })
        vim.cmd 'copen'
    ]]
    eq(H.line(child).texts.quickfix, ' QUICKFIX  TODOs · 1 item ')
    expect_no_errors()
end

return T
