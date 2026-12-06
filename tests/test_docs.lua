local H = require 'tests.helpers'

local eq = MiniTest.expect.equality

local child = H.new_child()
local T = H.new_set({}, { hooks = H.child_hooks(child) })

local function read(path)
    local f = assert(io.open(H.root .. '/' .. path))
    local text = f:read '*a'
    f:close()
    return text
end

---Every tag the help file defines, `*tag*` outside of examples.
local function help_tags()
    local tags, in_example = {}, false
    for line in read('doc/seamline.txt'):gmatch '[^\n]*' do
        if line:match '^<' then
            in_example = false
        end
        if not in_example then
            for tag in line:gmatch '%*([^%s*]+)%*' do
                tags[#tags + 1] = tag
            end
        end
        if line:match ' >%a*$' or line:match '^>%a*$' then
            in_example = true
        end
    end
    return tags
end

T['every help tag resolves'] = function()
    local tags = help_tags()
    eq(#tags > 20, true)
    -- Tags are generated in a copy, so the repository gets no doc/tags.
    local failed = child.lua(
        [[
        local root, tags = ...
        -- The help ftplugin needs the vimdoc treesitter parser, which a test child does not load.
        vim.cmd 'filetype plugin off'
        local dir = vim.fn.tempname()
        vim.fn.mkdir(dir .. '/doc', 'p')
        vim.fn.writefile(vim.fn.readfile(root .. '/doc/seamline.txt'), dir .. '/doc/seamline.txt')
        vim.cmd.helptags(dir .. '/doc')
        vim.opt.runtimepath:prepend(dir)
        local failed = {}
        for _, tag in ipairs(tags) do
            local ok, err = pcall(vim.cmd.help, tag)
            if not ok or vim.fn.expand('%:t') ~= 'seamline.txt' then
                failed[#failed + 1] = tag .. ': ' .. tostring(err)
            end
            pcall(vim.cmd.helpclose)
        end
        return failed
    ]],
        { H.root, tags }
    )
    eq(failed, {})
end

T[':help seamline opens the help file'] = function()
    local file = child.lua(
        [[
        vim.cmd 'filetype plugin off'
        local dir = vim.fn.tempname()
        vim.fn.mkdir(dir .. '/doc', 'p')
        vim.fn.writefile(vim.fn.readfile(... .. '/doc/seamline.txt'), dir .. '/doc/seamline.txt')
        vim.cmd.helptags(dir .. '/doc')
        vim.opt.runtimepath:prepend(dir)
        vim.cmd.help 'seamline'
        return vim.fn.expand '%:t'
    ]],
        { H.root }
    )
    eq(file, 'seamline.txt')
end

T['the README quick start runs'] = function()
    local block = read('README.md'):match '\n## [^\n]*Quick start\n.-```lua\n(.-)\n```'
    assert(block, 'README.md has no lua block under Quick start')
    child.lua(
        [[
        vim.o.laststatus = 2
        _G.notes = {}
        vim.notify = function(msg, level) table.insert(_G.notes, { msg = msg, level = level }) end
        local spec = assert(loadstring('return ' .. ...))()
        assert(spec[1] == 'ImmanuelHaffner/seamline.nvim', 'the spec names the plugin')
        spec.config()
    ]],
        { block }
    )
    H.flush(child)
    eq(child.lua_get '_G.notes', {})
    eq(child.lua "return require('seamline')._status().configured", true)
    local line = H.line(child)
    eq(vim.list_contains(line.names, 'mode'), true)
    eq(vim.list_contains(line.names, 'cursor'), true)
end

return T
