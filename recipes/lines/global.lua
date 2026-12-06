-- A dense line for a global statusline, `laststatus = 3`: one line for the whole editor, showing the current window's
-- file and position. The pending command needs `showcmdloc = 'statusline'`. Colours are Nord; pass the table to
-- `require('seamline').setup`.
local S = require 'seamline.segments'

local C = {
    bg = '#3b4252',
    bg2 = '#434c5e',
    bg3 = '#4c566a',
    fg = '#d8dee9',
    dark = '#2e3440',
    orange = '#d08770',
    red = '#bf616a',
    teal = '#8fbcbb',
    frost = '#88c0d0',
    blue = '#81a1c1',
}

return {
    fill = C.bg,
    segments = {
        mode = S.mode(),
        cwd = S.cwd { hl = { fg = C.fg, bg = C.bg3 }, priority = 60, shrink = 20 },
        git = S.git { hl = { fg = C.orange, bg = C.bg2 }, priority = 30 },
        file = S.file { hl = { fg = C.fg, bg = C.bg2 }, priority = 90, shrink = 40 },
        lsp = S.lsp { hl = { fg = C.teal, bg = C.bg }, priority = 10 },
        macro = S.macro { hl = { fg = C.dark, bg = C.red, bold = true }, priority = 95 },
        search = S.search { hl = { fg = C.dark, bg = C.teal }, priority = 70 },
        diagnostics = S.diagnostics { hl = { bg = C.bg2 }, priority = 50 },
        showcmd = S.showcmd { hl = { fg = C.fg, bg = C.bg3 }, priority = 20 },
        cursor = S.cursor { hl = { fg = C.dark, bg = C.frost }, priority = 80 },
        percent = S.percent { hl = { fg = C.dark, bg = C.blue }, priority = 40 },
    },
    lines = {
        {
            left = { 'mode', 'cwd', 'git', 'file' },
            center = { 'lsp' },
            right = { 'macro', 'search', 'diagnostics', 'showcmd', 'cursor', 'percent' },
        },
    },
}
