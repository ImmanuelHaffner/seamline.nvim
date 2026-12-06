-- Draws the images of `README.md` into `docs/images/` and those of `recipes/README.md`, whose scenes
-- `scripts/recipe_scenes.lua` lists, into `recipes/images/`; run it with `make screenshots`.
-- Each scene configures seamline with stub providers, so the images do not depend on the machine, evaluates the
-- statusline at the widths its rows give, and writes the cells as SVG. Powerline and block glyphs become vector
-- shapes, so the images need no Nerd Font to be viewed.

local root = vim.fn.fnamemodify(debug.getinfo(1, 'S').source:sub(2), ':p:h:h')
vim.opt.runtimepath:prepend(root)
vim.o.termguicolors = true
vim.o.laststatus = 2
vim.o.showtabline = 0

local S = require 'seamline.segments'
local seamline = require 'seamline'

-- Nord.
local C = {
    night = '#2e3440',
    night1 = '#3b4252',
    night2 = '#434c5e',
    night3 = '#4c566a',
    snow = '#d8dee9',
    snow3 = '#eceff4',
    frost1 = '#8fbcbb',
    frost2 = '#88c0d0',
    frost4 = '#5e81ac',
    red = '#bf616a',
    orange = '#d08770',
    yellow = '#ebcb8b',
    green = '#a3be8c',
    muted = '#7b88a1',
}

vim.api.nvim_set_hl(0, 'StatusLine', { fg = C.snow, bg = C.night1 })
vim.api.nvim_set_hl(0, 'DiagnosticError', { fg = C.red })
vim.api.nvim_set_hl(0, 'DiagnosticWarn', { fg = C.yellow })

local function fixed(value)
    return function()
        return value
    end
end

local BRANCH = '\u{e0a0}'

---The segments of every scene, core segments with stub providers.
local function segments()
    return {
        mode = S.mode { provider = fixed 'NORMAL' },
        cwd = S.cwd {
            provider = fixed '~/src/seamline.nvim',
            hl = { fg = C.snow3, bg = C.night3 },
            priority = 90,
            shrink = 30,
        },
        git = S.git {
            async = false,
            provider = fixed 'feat/transitions',
            hl = { fg = C.orange, bg = C.night2 },
            priority = 20,
        },
        file = S.file {
            provider = fixed {
                path = vim.env.HOME .. '/src/seamline.nvim/lua/seamline/init.lua',
                modified = true,
                readonly = false,
            },
            hl = { fg = C.snow, bg = C.night2 },
            priority = 70,
            shrink = 40,
        },
        lsp = S.lsp {
            provider = fixed { message = 'lua_ls: Indexing (42%)', frame = '⠹' },
            hl = { fg = C.frost1, bg = C.night2 },
            priority = 40,
            shrink = 10,
        },
        diagnostics = S.diagnostics { provider = fixed { 2, 5 }, hl = { bg = C.night3 }, priority = 50 },
        cursor = S.cursor {
            provider = fixed { line = 128, col = 17 },
            render = function(c)
                return ' ' .. c.line .. ':' .. c.col
            end,
            hl = { fg = C.night, bg = C.frost2 },
            priority = 60,
        },
        percent = S.percent { render = fixed ' 36% ', hl = { fg = C.snow3, bg = C.frost4 }, priority = 30 },
    }
end

---Options of `setup` over `segments()`.
local function opts(over)
    return vim.tbl_extend('force', { fill = C.night1, segments = segments() }, over)
end

local ROUNDED = { left = { { '\u{e0b4}', ink = 'left' } }, right = { { '\u{e0b6}', ink = 'right' } } }
local SLANTED = { left = { { '\u{e0bc}', ink = 'left' } }, right = { { '\u{e0ba}', ink = 'right' } } }

local HERO = {
    left = { 'mode', 'cwd', 'git' },
    center = { 'diagnostics' },
    right = { 'lsp', 'cursor', 'percent' },
}
local SHORT = { left = { 'mode', 'cwd', 'git' }, right = { 'cursor', 'percent' } }
-- The example of the help file's section on priorities.
local PRIORITIES = { left = { 'mode', 'cwd', 'git' }, right = { 'cursor' } }

---The naive scheme: each segment draws its own separator, coloured for the neighbour it expects.
local function naive(show_git)
    local function seg(text, hl, next_bg, visible)
        return {
            scope = 'global',
            on = {},
            provider = fixed(visible ~= false and text or nil),
            render = function(t)
                return { t, { '\u{e0b0}', fg = hl.bg, bg = next_bg } }
            end,
            hl = hl,
        }
    end
    return {
        fill = C.night1,
        transitions = { left = {}, right = {} },
        segments = {
            mode = seg(' NORMAL ', { fg = C.night, bg = '#81a1c1', bold = true }, C.orange),
            git = seg(' ' .. BRANCH .. ' main ', { fg = C.night, bg = C.orange }, C.night3, show_git),
            cwd = seg(' ~/src/app ', { fg = C.snow3, bg = C.night3 }, C.night1),
        },
        lines = { { left = { 'mode', 'git', 'cwd' } } },
    }
end

local function without_git()
    local o = opts { lines = { { left = { 'mode', 'git', 'cwd' } } } }
    o.segments.git = S.git { async = false, provider = fixed(nil), hl = { fg = C.night, bg = C.orange } }
    o.segments.cwd.provider = fixed '~/src/app'
    return o
end

local dim = { fg = C.muted, bg = C.night, force = true }
local INACTIVE = {
    lines = {
        {
            when = function(ctx)
                return not ctx.active
            end,
            left = { { 'file', hl = dim } },
            right = { { 'cursor', hl = dim } },
        },
        { left = { 'mode', 'file' }, right = { 'diagnostics', 'cursor', 'percent' } },
    },
}

local function rows(captions, columns, o)
    local out = {}
    for i, caption in ipairs(captions) do
        out[i] = { caption = caption, columns = columns[i], opts = o }
    end
    return out
end

local SCENES = {
    {
        name = 'hero',
        rows = rows({ '100 cols', '80 cols', '64 cols', '48 cols' }, { 100, 80, 64, 48 }, opts { lines = { HERO } }),
    },
    {
        name = 'naive',
        rows = {
            { caption = 'naive', columns = 36, opts = naive(true) },
            { caption = 'naive, no git', columns = 36, opts = naive(false) },
            { caption = 'seamline, no git', columns = 36, opts = without_git() },
        },
    },
    {
        name = 'transitions',
        rows = {
            { caption = 'default', columns = 72, opts = opts { lines = { SHORT } } },
            {
                caption = 'same',
                columns = 72,
                opts = opts {
                    lines = {
                        {
                            left = { 'mode', 'cwd', { 'git', hl = { fg = C.orange, bg = C.night3 } } },
                            right = { 'cursor', 'percent' },
                        },
                    },
                },
            },
            { caption = 'rounded', columns = 72, opts = opts { transitions = ROUNDED, lines = { SHORT } } },
            { caption = 'slanted', columns = 72, opts = opts { transitions = SLANTED, lines = { SHORT } } },
            {
                caption = 'edges',
                columns = 72,
                opts = opts { transitions = ROUNDED, edges = true, lines = { SHORT } },
            },
            {
                caption = 'per segment',
                columns = 72,
                opts = opts {
                    transitions = { left = {}, right = {} },
                    lines = {
                        {
                            left = { 'mode', { 'cwd', transition = ROUNDED.left }, 'git' },
                            right = { { 'cursor', transition = SLANTED.right }, 'percent' },
                        },
                    },
                },
            },
        },
    },
    {
        name = 'priorities',
        rows = rows(
            { '64', '56', '44', '38', '28', '20' },
            { 64, 56, 44, 38, 28, 20 },
            opts { lines = { PRIORITIES } }
        ),
    },
    {
        name = 'inactive',
        rows = {
            { caption = 'active', columns = 80, opts = opts(INACTIVE) },
            { caption = 'inactive', columns = 80, opts = opts(INACTIVE), inactive = true },
        },
    },
}

---Evaluates window `win`'s statusline and resolves every display cell's visible colours and attributes, merging the
---stacked groups Neovim reports for each section: `nocombine` drops the attributes below it, `reverse` swaps colours.
local function cells_of(win)
    local r = vim.api.nvim_eval_statusline(vim.o.statusline, { winid = win, highlights = true })
    local function hex(n)
        return n and ('#%06x'):format(n) or nil
    end
    local styles = {}
    for i, h in ipairs(r.highlights) do
        local merged = {}
        for _, name in ipairs(h.groups or { h.group }) do
            local def = vim.api.nvim_get_hl(0, { name = name, link = false })
            if def.nocombine then
                merged = { fg = merged.fg, bg = merged.bg }
            end
            for k, v in pairs(def) do
                merged[k] = v
            end
        end
        local fg, bg = hex(merged.fg), hex(merged.bg)
        if merged.reverse then
            fg, bg = bg, fg
        end
        styles[i] = { fg = fg, bg = bg, bold = merged.bold, italic = merged.italic }
    end
    local cells, h, str = {}, 0, r.str
    for _, pos in ipairs(vim.str_utf_pos(str)) do
        while r.highlights[h + 1] and r.highlights[h + 1].start <= pos - 1 do
            h = h + 1
        end
        local char = str:sub(pos, pos + vim.str_utf_end(str, pos))
        for k = 1, vim.api.nvim_strwidth(char) do
            cells[#cells + 1] = vim.tbl_extend('force', styles[h] or {}, { text = k == 1 and char or '' })
        end
    end
    return cells
end

-- Cell geometry and the frame, in pixels.
local CW, CH, BASELINE, FONT = 9, 22, 15.5, 15
local PAD, GAP, CAPTION_FONT, CAPTION_CW = 16, 10, 13, 7.8
local FRAME, CAPTION = '#1f232b', '#8a93a5'
local FONTS = "'DejaVu Sans Mono', Menlo, Consolas, 'Liberation Mono', monospace"

local function poly(...)
    local p = { ... }
    local d = ('M%g %g'):format(p[1], p[2])
    for i = 3, #p, 2 do
        d = d .. ('L%g %g'):format(p[i], p[i + 1])
    end
    return d
end

---Shapes of block and powerline glyphs: `fun(x, y, w, h)` returning a path and whether it is filled or stroked.
local SHAPES = {
    -- The branch symbol: a trunk ending in a dot, and a fork from a second dot joining it.
    ['\u{e0a0}'] = function(x, y)
        local function dot(cx, cy)
            return ('M%g %ga1.5 1.5 0 1 0 3 0a1.5 1.5 0 1 0 -3 0'):format(cx - 1.5, cy)
        end
        local trunk, tip = x + 2.5, x + 7
        local d = ('M%g %gV%g'):format(trunk, y + 5, y + 16)
            .. ('M%g %gC%g %g %g %g %g %g'):format(tip, y + 7.5, tip, y + 11, trunk, y + 10, trunk, y + 13.5)
        return d .. dot(trunk, y + 17.5) .. dot(tip, y + 6), false
    end,
    ['\u{e0b0}'] = function(x, y, w, h)
        return poly(x, y, x + w, y + h / 2, x, y + h) .. 'Z', true
    end,
    ['\u{e0b1}'] = function(x, y, w, h)
        return poly(x, y, x + w - 1, y + h / 2, x, y + h), false
    end,
    ['\u{e0b2}'] = function(x, y, w, h)
        return poly(x + w, y, x, y + h / 2, x + w, y + h) .. 'Z', true
    end,
    ['\u{e0b3}'] = function(x, y, w, h)
        return poly(x + w, y, x + 1, y + h / 2, x + w, y + h), false
    end,
    ['\u{e0b4}'] = function(x, y, w, h)
        return ('M%g %gA%g %g 0 0 1 %g %gZ'):format(x, y, w, h / 2, x, y + h), true
    end,
    ['\u{e0b6}'] = function(x, y, w, h)
        return ('M%g %gA%g %g 0 0 0 %g %gZ'):format(x + w, y, w, h / 2, x + w, y + h), true
    end,
    ['\u{e0b8}'] = function(x, y, w, h)
        return poly(x, y, x + w, y + h, x, y + h) .. 'Z', true
    end,
    ['\u{e0ba}'] = function(x, y, w, h)
        return poly(x + w, y, x + w, y + h, x, y + h) .. 'Z', true
    end,
    ['\u{e0bc}'] = function(x, y, w, h)
        return poly(x, y, x + w, y, x, y + h) .. 'Z', true
    end,
    ['\u{e0be}'] = function(x, y, w, h)
        return poly(x, y, x + w, y, x + w, y + h) .. 'Z', true
    end,
    ['\u{2590}'] = function(x, y, w, h)
        return poly(x + w / 2, y, x + w, y, x + w, y + h, x + w / 2, y + h) .. 'Z', true
    end,
    -- Icons of a Nerd Font, which a viewer's fonts may lack, become a dot in their colour.
    icon = function(x, y, w, h)
        return ('M%g %ga3 3 0 1 0 6 0a3 3 0 1 0 -6 0'):format(x + w / 2 - 3, y + h / 2), true
    end,
}

-- The lower eighth blocks, U+2581 to U+2588.
for k = 1, 8 do
    SHAPES[vim.fn.nr2char(0x2580 + k)] = function(x, y, w, h)
        local top = y + h * (1 - k / 8)
        return poly(x, top, x + w, top, x + w, y + h, x, y + h) .. 'Z', true
    end
end

---The shape a cell's glyph is drawn as, if any.
local function shape_of(text)
    if SHAPES[text] then
        return SHAPES[text]
    end
    local cp = text ~= '' and vim.fn.char2nr(text) or 0
    if (cp >= 0xe000 and cp <= 0xf8ff) or cp >= 0xf0000 then
        return SHAPES.icon
    end
end

local function esc(s)
    return (s:gsub('[&<>"]', { ['&'] = '&amp;', ['<'] = '&lt;', ['>'] = '&gt;', ['"'] = '&quot;' }))
end

---One row of cells at height `y`, starting at `x0`, as SVG elements appended to `out`.
local function draw_row(out, cells, x0, y)
    local i = 1
    while i <= #cells do
        local j = i
        while cells[j + 1] and cells[j + 1].bg == cells[i].bg do
            j = j + 1
        end
        out[#out + 1] = ('<rect x="%g" y="%g" width="%g" height="%g" fill="%s"/>'):format(
            x0 + (i - 1) * CW,
            y,
            (j - i + 1) * CW,
            CH,
            cells[i].bg or 'none'
        )
        i = j + 1
    end
    local runs = {}
    for k, cell in ipairs(cells) do
        local x = x0 + (k - 1) * CW
        local shape = shape_of(cell.text)
        if shape then
            local d, filled = shape(x, y, CW, CH)
            local paint = filled and ('fill="%s"'):format(cell.fg)
                or ('fill="none" stroke="%s" stroke-width="1.2"'):format(cell.fg)
            out[#out + 1] = ('<path d="%s" %s/>'):format(d, paint)
        elseif cell.text ~= '' and cell.text ~= ' ' then
            local style = ('fill="%s"%s%s'):format(
                cell.fg,
                cell.bold and ' font-weight="bold"' or '',
                cell.italic and ' font-style="italic"' or ''
            )
            local run = runs[#runs]
            if not run or run.style ~= style then
                run = { style = style, xs = {}, chars = {} }
                runs[#runs + 1] = run
            end
            run.xs[#run.xs + 1] = ('%g'):format(x)
            run.chars[#run.chars + 1] = esc(cell.text)
        end
    end
    for _, run in ipairs(runs) do
        out[#out + 1] = ('<text x="%s" y="%g" %s>%s</text>'):format(
            table.concat(run.xs, ' '),
            y + BASELINE,
            run.style,
            table.concat(run.chars)
        )
    end
end

local function svg(rows)
    local gutter, columns = 0, 0
    for _, row in ipairs(rows) do
        gutter = math.max(gutter, math.ceil(#row.caption * CAPTION_CW) + 14)
        columns = math.max(columns, #row.cells)
    end
    local width = 2 * PAD + gutter + columns * CW
    local height = 2 * PAD + #rows * CH + (#rows - 1) * GAP
    local out = {
        ('<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d" viewBox="0 0 %d %d" font-family="%s" font-size="%d">'):format(
            width,
            height,
            width,
            height,
            FONTS,
            FONT
        ),
        ('<rect width="%d" height="%d" rx="10" fill="%s"/>'):format(width, height, FRAME),
    }
    for r, row in ipairs(rows) do
        local y = PAD + (r - 1) * (CH + GAP)
        out[#out + 1] = ('<text x="%g" y="%g" text-anchor="end" font-size="%d" fill="%s">%s</text>'):format(
            PAD + gutter - 14,
            y + BASELINE - 1,
            CAPTION_FONT,
            CAPTION,
            esc(row.caption)
        )
        out[#out + 1] = '<g shape-rendering="crispEdges">'
        draw_row(out, row.cells, PAD + gutter, y)
        out[#out + 1] = '</g>'
    end
    out[#out + 1] = '</svg>'
    return table.concat(out, '\n') .. '\n'
end

local notes = {}
---@diagnostic disable-next-line: duplicate-set-field
vim.notify = function(msg)
    notes[#notes + 1] = msg
end

-- Without a UI the screen keeps its startup size whatever `columns` says, and redrawing a statusline wider than it
-- aborts Neovim. The images come from `nvim_eval_statusline`, which needs no screen, so redraws are skipped.
local cmd = vim.cmd
vim.cmd = setmetatable({}, {
    __index = cmd,
    __call = function(_, command)
        if not command:match '^redrawstatus' then
            cmd(command)
        end
    end,
})

for _, scene in ipairs(SCENES) do
    scene.dir = 'docs/images'
end
vim.list_extend(SCENES, assert(loadfile(root .. '/scripts/recipe_scenes.lua'))(root))

---Drops the cells at the end of `cells` that show only the fill, so a segment drawn alone ends at its transition.
local function trim(cells, fill)
    while #cells > 0 and cells[#cells].bg == fill and (cells[#cells].text == ' ' or cells[#cells].text == '') do
        cells[#cells] = nil
    end
end

-- A buffer whose cursor is 36% of the way through, for the `%p` of percent segments.
local lines = {}
for i = 1, 300 do
    lines[i] = ''
end

for _, scene in ipairs(SCENES) do
    for _, row in ipairs(scene.rows) do
        -- Without a UI a window keeps its width when `columns` changes; a new tab takes the new one.
        vim.o.columns = row.columns
        vim.cmd 'tabnew'
        vim.cmd 'silent tabonly'
        vim.api.nvim_buf_set_lines(0, 0, -1, false, lines)
        vim.api.nvim_win_set_cursor(0, { 108, 0 })
        vim.bo.modified = false
        seamline.setup(row.opts)
        local win = vim.api.nvim_get_current_win()
        if row.inactive then
            vim.cmd 'split'
        end
        row.cells = cells_of(win)
        if row.trim then
            trim(row.cells, row.opts.fill)
        end
        -- Runs what the draw scheduled, such as the notification of a failing segment.
        vim.wait(10)
        local errs = require('seamline.errors').list()
        if #notes > 0 or #errs > 0 then
            error(('%s, %s: %s'):format(scene.name, row.caption, vim.inspect { notes, errs }))
        end
        local text = vim.tbl_map(function(c)
            return c.text
        end, row.cells)
        print(('%-12s %-18s |%s|'):format(scene.name, row.caption, table.concat(text)))
    end
    vim.fn.mkdir(root .. '/' .. scene.dir, 'p')
    local f = assert(io.open(root .. '/' .. scene.dir .. '/' .. scene.name .. '.svg', 'w'))
    f:write(svg(scene.rows))
    f:close()
end
