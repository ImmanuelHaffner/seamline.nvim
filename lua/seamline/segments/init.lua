-- The core segments: factories that take options and return ordinary segment specifications, built only on
-- Neovim's own APIs and, for `git`, the `git` command.

local M = {}

M.NAMES = { 'mode', 'cwd', 'file', 'git', 'diagnostics', 'lsp', 'search', 'macro', 'showcmd', 'cursor', 'percent' }

for _, name in ipairs(M.NAMES) do
    M[name] = function(opts)
        return require('seamline.segments.' .. name).new(opts)
    end
end

return M
