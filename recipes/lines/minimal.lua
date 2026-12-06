-- Minimal: no glyphs and no backgrounds, only coloured text on the line's fill, separated by spaces. Colours are
-- Nord; pass the table to `require('seamline').setup`.
local S = require 'seamline.segments'

local C = {
    bg = '#2e3440',
    fg = '#d8dee9',
    muted = '#616e88',
    orange = '#d08770',
    frost = '#88c0d0',
}
-- The mode is shown in its colour rather than on it.
local MODE = {
    NORMAL = '#81a1c1',
    INSERT = '#a3be8c',
    VISUAL = '#b48ead',
    ['V-LINE'] = '#b48ead',
    ['V-BLOCK'] = '#b48ead',
    REPLACE = '#bf616a',
    COMMAND = '#ebcb8b',
    TERMINAL = '#88c0d0',
}

return {
    fill = C.bg,
    transitions = { left = {}, right = {} },
    segments = {
        mode = S.mode {
            hl = function(name)
                return { fg = MODE[name] or MODE.NORMAL, bold = true }
            end,
        },
        file = S.file { hl = { fg = C.fg }, priority = 90, shrink = 30 },
        diagnostics = S.diagnostics { priority = 50 },
        git = S.git { hl = { fg = C.orange }, priority = 20 },
        cursor = S.cursor { hl = { fg = C.frost }, priority = 80 },
        percent = S.percent { hl = { fg = C.muted }, priority = 40 },
    },
    lines = {
        {
            when = function(ctx)
                return not ctx.active
            end,
            left = { { 'file', hl = { fg = C.muted, force = true } } },
        },
        { left = { 'mode', 'file' }, right = { 'diagnostics', 'git', 'cursor', 'percent' } },
    },
}
