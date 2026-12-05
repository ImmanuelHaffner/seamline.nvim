-- The editor mode, named and coloured per mode.

local util = require 'seamline.segments.util'

local M = {}

---Names by mode as `nvim_get_mode()` reports it; a mode not listed is looked up by its first character.
M.NAMES = {
    n = 'NORMAL',
    no = 'O-PENDING',
    nov = 'O-PENDING',
    noV = 'O-PENDING',
    ['no\22'] = 'O-PENDING',
    niI = 'NORMAL',
    niR = 'NORMAL',
    niV = 'NORMAL',
    nt = 'NORMAL',
    ntT = 'NORMAL',
    v = 'VISUAL',
    vs = 'VISUAL',
    V = 'V-LINE',
    Vs = 'V-LINE',
    ['\22'] = 'V-BLOCK',
    ['\22s'] = 'V-BLOCK',
    s = 'SELECT',
    S = 'S-LINE',
    ['\19'] = 'S-BLOCK',
    i = 'INSERT',
    ic = 'INSERT',
    ix = 'INSERT',
    R = 'REPLACE',
    Rc = 'REPLACE',
    Rx = 'REPLACE',
    Rv = 'V-REPLACE',
    Rvc = 'V-REPLACE',
    Rvx = 'V-REPLACE',
    c = 'COMMAND',
    cr = 'COMMAND',
    cv = 'EX',
    cvr = 'EX',
    r = 'PROMPT',
    rm = 'MORE',
    ['r?'] = 'CONFIRM',
    ['!'] = 'SHELL',
    t = 'TERMINAL',
}

---Background by mode name; the foreground is `fg` for all of them.
M.COLORS = {
    NORMAL = '#81a1c1',
    ['O-PENDING'] = '#81a1c1',
    VISUAL = '#b48ead',
    ['V-LINE'] = '#b48ead',
    ['V-BLOCK'] = '#b48ead',
    SELECT = '#d08770',
    ['S-LINE'] = '#d08770',
    ['S-BLOCK'] = '#d08770',
    INSERT = '#a3be8c',
    REPLACE = '#bf616a',
    ['V-REPLACE'] = '#bf616a',
    COMMAND = '#ebcb8b',
    EX = '#ebcb8b',
    PROMPT = '#ebcb8b',
    MORE = '#ebcb8b',
    CONFIRM = '#ebcb8b',
    SHELL = '#88c0d0',
    TERMINAL = '#88c0d0',
}

---The mode segment. Factory options: `names` and `colors`, merged over `M.NAMES` and `M.COLORS`, and `fg`, the
---foreground over every mode colour; any other field overrides the segment's.
---@param opts? table
---@return table
function M.new(opts)
    local own, rest = util.split(opts, { 'names', 'colors', 'fg' })
    local names = util.merge(M.NAMES, own.names)
    local colors = util.merge(M.COLORS, own.colors)
    local fg = own.fg or '#2e3440'
    return util.merge({
        scope = 'global',
        on = 'ModeChanged',
        provider = function()
            local mode = vim.api.nvim_get_mode().mode
            return names[mode] or names[mode:sub(1, 1)] or mode
        end,
        render = function(name)
            return ' ' .. name .. ' '
        end,
        hl = function(name)
            return { fg = fg, bg = colors[name] or colors.NORMAL, bold = true }
        end,
        priority = 100,
    }, rest)
end

return M
