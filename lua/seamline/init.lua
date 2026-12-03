---Configuration passed to `setup`; `seamline.spec` documents and validates its fields.
---@alias seamline.Opts table<string, any>

local spec = require 'seamline.spec'

local M = {}

-- The line `:h 'statusline'` gives as emulating Neovim's default statusline with 'ruler' set.
local FALLBACK = '%<%f %h%w%m%r%=%-14.(%l,%c%V%) %P'

---The running configuration; `nil` until a `setup` succeeds.
---@type seamline.Config?
local config

---Configures seamline and installs it as the global statusline.
---An invalid configuration is reported, and the previous one keeps running.
---@param opts? seamline.Opts
function M.setup(opts)
    local normalized, errors = spec.normalize(opts)
    if not normalized then
        vim.notify('seamline: invalid configuration\n' .. table.concat(errors, '\n'), vim.log.levels.ERROR)
        return
    end
    config = normalized
    vim.o.statusline = "%!v:lua.require'seamline'.draw()"
end

---Builds the statusline of the window Neovim is drawing; the `statusline` expression calls it.
---@return string
function M.draw()
    return FALLBACK
end

return M
