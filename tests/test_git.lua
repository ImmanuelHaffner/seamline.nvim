local H = require 'tests.helpers'

local eq = MiniTest.expect.equality

local child = H.new_child()
local T = H.new_set({ 'Core segments', 'Pipeline/Async providers' }, { hooks = H.child_hooks(child) })

-- The only tests that spawn processes: `git` against repositories under the test process's temporary HOME, which
-- children inherit along with this environment.
vim.env.GIT_CONFIG_NOSYSTEM = '1'
vim.env.GIT_CONFIG_GLOBAL = '/dev/null'

local function git(dir, ...)
    local res = vim.system({ 'git', '-c', 'user.name=t', '-c', 'user.email=t@t', ... }, { cwd = dir, text = true })
        :wait()
    assert(res.code == 0, res.stderr)
    return vim.trim(res.stdout)
end

---Creates a repository at `$HOME/<name>` on `branch`, with one commit, unless it exists; returns its path.
local function repo(name, branch)
    local dir = vim.env.HOME .. '/' .. name
    if vim.fn.isdirectory(dir .. '/.git') == 0 then
        vim.fn.mkdir(dir, 'p')
        git(dir, 'init', '-q', '-b', branch)
        git(dir, 'commit', '-q', '--allow-empty', '-m', 'init')
    end
    return dir
end

-- `_G.spawned` counts `git symbolic-ref` processes.
local function setup(cwd)
    child.lua(
        [[
        vim.o.laststatus = 2
        vim.cmd.cd(...)
        _G.notes, _G.spawned = {}, 0
        vim.notify = function(msg, level) table.insert(_G.notes, { msg = msg, level = level }) end
        local system = vim.system
        vim.system = function(cmd, ...)
            if cmd[2] == 'symbolic-ref' then _G.spawned = _G.spawned + 1 end
            return system(cmd, ...)
        end
        local S = require 'seamline.segments'
        local filler = { on = {}, provider = function() return 'xxxxxx' end, priority = 100 }
        require('seamline').setup { segments = { git = S.git(), filler = filler }, lines = { { left = { 'git', 'filler' } } } }
    ]],
        { cwd }
    )
end

local ICON = '\u{e0a0}'

local function shown(head)
    return ' ' .. ICON .. (head and ' ' .. head or '') .. ' '
end

---Draws window `win` until `git` shows `want`, or nil for hidden once its value arrived; returns what it shows.
local function wait_for(want, win)
    win = win or child.api.nvim_get_current_win()
    child.lua(
        [[
        local win, want = ...
        vim.wait(5000, function()
            vim.api.nvim_eval_statusline(vim.o.statusline, { winid = win })
            local spans = require('seamline.debug').last(win)
            local shown
            for _, s in ipairs(spans and spans.segments or {}) do
                if s.name == 'git' then shown = true end
            end
            if want == vim.NIL then
                for _, e in pairs(require('seamline.cache').entries 'git') do
                    if e.has_value and not shown then return true end
                end
                return false
            end
            local str = vim.api.nvim_eval_statusline(vim.o.statusline, { winid = win }).str
            return str:find(want, 1, true) ~= nil
        end, 10)
    ]],
        { win, want == nil and vim.NIL or want }
    )
    return H.line(child, win).texts.git
end

T['shows the branch'] = function()
    setup(repo('branch', 'main'))
    eq(wait_for 'main', shown 'main')
end

T['shows a detached HEAD'] = function()
    local dir = repo('detached', 'main')
    git(dir, 'checkout', '-q', '--detach')
    local sha = git(dir, 'rev-parse', '--short', 'HEAD')
    setup(dir)
    eq(wait_for(sha), shown('HEAD detached at ' .. sha))
end

T['hides outside a repository'] = function()
    local dir = vim.env.HOME .. '/plain'
    vim.fn.mkdir(dir, 'p')
    setup(dir)
    eq(wait_for(nil), nil)
    eq(child.lua "return require('seamline.errors').list()", {})
    eq(child.lua_get '_G.notes', {})
end

T['follows a directory change'] = function()
    local one, two = repo('first', 'main'), repo('second', 'topic')
    setup(one)
    eq(wait_for 'main', shown 'main')
    child.lua('vim.cmd.cd(...)', { two })
    eq(wait_for 'topic', shown 'topic')
end

T['windows in one repository share a run'] = function()
    setup(repo('shared', 'main'))
    child.cmd 'split'
    local wins = child.api.nvim_list_wins()
    wait_for('main', wins[1])
    eq(wait_for('main', wins[2]), shown 'main')
    eq(child.lua_get '_G.spawned', 1)
end

T['shrinks to its icon'] = function()
    setup(repo('narrow', 'main'))
    wait_for 'main'
    -- The fixed filler and git at full width need 16 cells with their transitions; the icon fits in 12.
    child.o.columns = 12
    eq(H.line(child).texts.git, shown())
end

return T
