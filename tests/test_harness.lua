local H = require 'tests.helpers'

local expect = MiniTest.expect
local T = H.new_set {}

-- The Neovim installation: its runtime and the library directory beside it share this prefix.
local function nvim_prefix(runtime)
    return vim.fn.fnamemodify(runtime, ':h:h:h')
end

T['test processes are hermetic'] = function()
    local tmp = vim.env.SEAMLINE_TEST_TMP
    expect.no_equality(tmp, nil)
    for _, var in ipairs { 'HOME', 'XDG_CONFIG_HOME', 'XDG_DATA_HOME', 'XDG_STATE_HOME', 'XDG_CACHE_HOME' } do
        expect.equality(H.outside(vim.env[var], { tmp }), {}, { fail_reason = var .. ' lies outside ' .. tmp })
    end
    expect.equality(H.outside(vim.o.runtimepath, { H.root, nvim_prefix(vim.env.VIMRUNTIME) }), {})
end

T['children are hermetic'] = function()
    local child = H.new_child()
    child.restart { '-u', H.root .. '/tests/child_init.lua' }
    MiniTest.finally(child.stop)
    local rtp, runtime = child.o.runtimepath, child.env.VIMRUNTIME
    expect.equality(H.outside(rtp, { H.root, nvim_prefix(runtime) }), {})
end

---@class RunResult
---@field code integer
---@field stdout string
---@field seconds number
---@field file string

---Runs scripts/test.sh on one fixture file.
---@return RunResult
local function run_fixture(name, env)
    local file = 'tests/fixtures/runner/' .. name
    local start = vim.uv.hrtime()
    local res = vim.system(
        { 'sh', H.root .. '/scripts/test.sh' },
        { env = vim.tbl_extend('force', { FILES = file }, env or {}), text = true }
    ):wait()
    return { code = res.code, stdout = res.stdout, seconds = (vim.uv.hrtime() - start) / 1e9, file = file }
end

T['the runner reports a failing file'] = function()
    local res = run_fixture 'fixture_fail.lua'
    expect.no_equality(res.code, 0)
    H.expect_contains(res.stdout, 'FAILED ' .. res.file)
end

T['the runner kills a hung file'] = function()
    local res = run_fixture('fixture_hang.lua', { TIMEOUT = '2' })
    expect.no_equality(res.code, 0)
    expect.equality(res.seconds < 5, true, { fail_reason = ('took %.1fs'):format(res.seconds) })
    H.expect_contains(res.stdout, 'HUNG   ' .. res.file)
end

T['the runner passes a passing file'] = function()
    local res = run_fixture 'fixture_pass.lua'
    expect.equality(res.code, 0, { fail_reason = res.stdout })
    H.expect_contains(res.stdout, '1 files in ')
end

return T
