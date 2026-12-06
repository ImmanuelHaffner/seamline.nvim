-- Classic powerline: chevrons between segments, the mode and file on the left, the position on the right, and a
-- dimmed line for inactive windows. Colours are Nord; pass the table to `require('seamline').setup`.
local S = require 'seamline.segments'

local C = {
    bg = '#3b4252',
    bg2 = '#434c5e',
    bg3 = '#4c566a',
    fg = '#d8dee9',
    dark = '#2e3440',
    orange = '#d08770',
    frost = '#88c0d0',
    blue = '#81a1c1',
    teal = '#8fbcbb',
    red = '#bf616a',
}
local dim = { fg = '#616e88', bg = '#2e3440', force = true }

return {
    fill = C.bg,
    segments = {
        mode = S.mode(),
        git = S.git { hl = { fg = C.dark, bg = C.orange }, priority = 20 },
        file = S.file { hl = { fg = C.fg, bg = C.bg3 }, priority = 90, shrink = 30 },
        macro = S.macro { hl = { fg = C.dark, bg = C.red, bold = true }, priority = 95 },
        lsp = S.lsp { hl = { fg = C.teal, bg = C.bg2 }, priority = 10 },
        diagnostics = S.diagnostics { hl = { bg = C.bg2 }, priority = 50 },
        search = S.search { hl = { fg = C.dark, bg = C.teal }, priority = 70 },
        cursor = S.cursor { hl = { fg = C.dark, bg = C.frost }, priority = 80 },
        percent = S.percent { hl = { fg = C.dark, bg = C.blue }, priority = 40 },
    },
    lines = {
        {
            when = function(ctx)
                return not ctx.active
            end,
            left = { { 'file', hl = dim } },
            right = { { 'cursor', hl = dim } },
        },
        {
            left = { 'mode', 'git', 'file' },
            center = { 'macro' },
            right = { 'lsp', 'diagnostics', 'search', 'cursor', 'percent' },
        },
    },
}
