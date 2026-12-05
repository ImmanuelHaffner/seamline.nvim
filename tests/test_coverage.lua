local H = require 'tests.helpers'

local eq = MiniTest.expect.equality

local T = H.new_set {}

---Runs the coverage check on the fixture design and the fixture tests under `dir`.
local function check(dir)
    local res = vim.system({
        vim.v.progpath,
        '--clean',
        '-l',
        'scripts/check_design_coverage.lua',
        'tests/fixtures/coverage/design.md',
        'tests/fixtures/coverage/' .. dir,
        'cov_*.lua',
    }, { cwd = H.root, text = true }):wait()
    return res.code, res.stdout .. res.stderr
end

T['exempt sections need no test'] = function()
    local code, out = check 'complete'
    eq(code, 0)
    H.expect_contains(out, 'All 8 sections')
end

T['an uncovered section fails'] = function()
    local code, out = check 'uncovered'
    eq(code, 1)
    H.expect_contains(out, 'Sections without a test:\n  Pipeline/Async providers\n')
end

T['nested headings form paths'] = function()
    local _, out = check 'uncovered'
    H.expect_contains(out, 'Pipeline/Async providers')
    eq(out:find('Not a heading', 1, true), nil)
end

T['a stale declaration fails'] = function()
    local code, out = check 'stale'
    eq(code, 1)
    H.expect_contains(out, 'Declared sections that do not exist:\n  Layout/Removed (declared in')
end

T['the repository covers its design'] = function()
    local res = vim.system(
        { vim.v.progpath, '--clean', '-l', 'scripts/check_design_coverage.lua' },
        { cwd = H.root, text = true }
    ):wait()
    if res.code ~= 0 then
        error(res.stdout .. res.stderr, 0)
    end
end

return T
