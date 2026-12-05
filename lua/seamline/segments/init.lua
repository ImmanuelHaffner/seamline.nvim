-- The core segments: factories that take options and return ordinary segment specifications, built only on
-- Neovim's own APIs.

local M = {}

for _, name in ipairs { 'mode', 'cwd', 'file', 'diagnostics', 'lsp', 'search', 'macro', 'showcmd', 'cursor', 'percent' } do
    M[name] = function(opts)
        return require('seamline.segments.' .. name).new(opts)
    end
end

return M
