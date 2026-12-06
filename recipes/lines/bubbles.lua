-- Bubbles: rounded segments floating on the editor's background, with rounded outer edges, and a dimmed line for
-- inactive windows. Colours are Nord; pass the table to `require('seamline').setup`.
local S = require 'seamline.segments'

local C = {
    bg = '#2e3440',
    bg2 = '#434c5e',
    bg3 = '#4c566a',
    fg = '#e5e9f0',
    dark = '#2e3440',
    purple = '#b48ead',
    green = '#a3be8c',
    frost = '#88c0d0',
}
local dim = { fg = '#616e88', bg = '#3b4252', force = true }

return {
    fill = C.bg,
    edges = true,
    transitions = {
        left = { { '\u{e0b4}', ink = 'left' } },
        right = { { '\u{e0b6}', ink = 'right' } },
    },
    segments = {
        mode = S.mode(),
        file = S.file { hl = { fg = C.fg, bg = C.bg3 }, priority = 90, shrink = 30 },
        macro = S.macro { hl = { fg = C.dark, bg = C.purple, bold = true }, priority = 95 },
        diagnostics = S.diagnostics { hl = { bg = C.bg2 }, priority = 50 },
        git = S.git { hl = { fg = C.dark, bg = C.green }, priority = 20 },
        cursor = S.cursor { hl = { fg = C.dark, bg = C.frost }, priority = 80 },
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
            left = { 'mode', 'file' },
            center = { 'macro' },
            right = { 'diagnostics', 'git', 'cursor' },
        },
    },
}
