-- Init file of test processes: the repository and the pinned mini.test on 'runtimepath', nothing else.
local root = vim.fn.fnamemodify(debug.getinfo(1, 'S').source:sub(2), ':p:h:h')
vim.opt.runtimepath:prepend(root)
vim.opt.runtimepath:append(root .. '/deps/mini.test')
-- Lets test files `require 'tests.helpers'` from any working directory.
package.path = root .. '/?.lua;' .. package.path

local MiniTest = require 'mini.test'
MiniTest.setup { execute = { reporter = MiniTest.gen_reporter.stdout() } }

-- Runs one file; the stdout reporter exits when it finishes, non-zero on failure. Without this wrapper a file
-- that fails to load or defines no case would leave the headless process waiting until the runner's timeout.
function _G.run_test_file(file)
    local ok, err = pcall(MiniTest.run_file, file)
    if not ok or #(MiniTest.current.all_cases or {}) == 0 then
        io.stdout:write((ok and (file .. ' defines no test case') or tostring(err)) .. '\n')
        vim.cmd 'cquit 1'
    end
end
