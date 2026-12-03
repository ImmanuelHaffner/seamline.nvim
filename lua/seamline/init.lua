---Configuration passed to `setup`.
---@alias seamline.Opts table<string, any>

local M = {}

-- The line `:h 'statusline'` gives as emulating Neovim's default statusline with 'ruler' set.
local FALLBACK = '%<%f %h%w%m%r%=%-14.(%l,%c%V%) %P'

---@type seamline.Opts
local config = {}

---Configures seamline and installs it as the global statusline.
---@param opts? seamline.Opts
function M.setup(opts)
    config = opts or {}
    vim.o.statusline = "%!v:lua.require'seamline'.draw()"
end

---Builds the statusline of the window Neovim is drawing; the `statusline` expression calls it.
---@return string
function M.draw()
    return FALLBACK
end

return M
