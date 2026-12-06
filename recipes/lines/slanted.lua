-- Slanted: segments cut on the diagonal, the working directory and branch on the left, language server progress and
-- the position on the right. Colours are Nord; pass the table to `require('seamline').setup`.
local S = require 'seamline.segments'

local C = {
    bg = '#3b4252',
    bg2 = '#434c5e',
    bg3 = '#4c566a',
    fg = '#eceff4',
    dark = '#2e3440',
    yellow = '#ebcb8b',
    teal = '#8fbcbb',
    blue = '#5e81ac',
    frost = '#88c0d0',
}

return {
    fill = C.bg,
    transitions = {
        left = { { '\u{e0bc}', ink = 'left' } },
        right = { { '\u{e0ba}', ink = 'right' } },
    },
    segments = {
        mode = S.mode(),
        cwd = S.cwd { hl = { fg = C.fg, bg = C.bg3 }, priority = 90, shrink = 30 },
        git = S.git { hl = { fg = C.dark, bg = C.yellow }, priority = 20 },
        lsp = S.lsp { hl = { fg = C.teal, bg = C.bg2 }, priority = 10 },
        diagnostics = S.diagnostics { hl = { bg = C.bg2 }, priority = 50 },
        cursor = S.cursor { hl = { fg = C.fg, bg = C.blue }, priority = 80 },
        percent = S.percent { hl = { fg = C.dark, bg = C.frost }, priority = 40 },
    },
    lines = {
        { left = { 'mode', 'cwd', 'git' }, right = { 'lsp', 'diagnostics', 'cursor', 'percent' } },
    },
}
