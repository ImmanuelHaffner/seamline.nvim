-- Init file of child Neovims, which mini.test starts with `--clean`: only the repository is added.
local root = vim.fn.fnamemodify(debug.getinfo(1, 'S').source:sub(2), ':p:h:h')
vim.opt.runtimepath:prepend(root)
vim.o.termguicolors = true
-- Lets children `require 'tests.clock'`.
package.path = root .. '/?.lua;' .. package.path
