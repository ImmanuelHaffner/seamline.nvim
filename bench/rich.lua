-- A rich line, measured to watch the cost of a realistic configuration rather than held to the budgets: modelled
-- on the author's own, with two lines chosen by `when`, `hl` functions, a slot, an adaptive breadcrumb of styled
-- chunks, a custom transition, and segments that change on every cursor move. Values are fake, so a measurement
-- depends only on seamline's own work.
--
-- Pinned like the baseline line: a change to it bumps `M.VERSION` and is a commit of its own.

local M = {}

M.NAME = 'rich-13'
M.VERSION = 1

M.COLUMNS = 200
M.NARROW = 90

---The cursor position, changed by the cursor-move scenario.
M.state = { line = 1 }

local c = {
    fg = '#d6deeb',
    gray = '#262a39',
    gray3 = '#36414a',
    light_red = '#ff869a',
    dark_red = '#ab0300',
    red2 = '#ff6363',
    orange = '#f78c6c',
    orange2 = '#ffcb8b',
    light_orange = '#ecc48d',
    purple3 = '#da70d6',
    blue = '#82aaff',
    green = '#c5e478',
    yellow = '#ffd602',
    magenta = '#c792ea',
}

local CRUMBS = {
    { icon = '\u{f0317} ', name = 'seamline', fg = c.orange2 },
    { icon = '\u{f0317} ', name = 'compose', fg = c.orange2 },
    { icon = '\u{f0295} ', name = 'line', fg = c.blue },
    { icon = '\u{f0169} ', name = 'out', fg = c.magenta, bold = true },
}

local function crumbs(from)
    local chunks = { ' ' } ---@type (string|table)[]
    if from > 1 then
        chunks[#chunks + 1] = { '… \u{e0b1} ', fg = c.gray }
    end
    for i = from, #CRUMBS do
        if i > from then
            chunks[#chunks + 1] = { '\u{e0b1} ', fg = c.gray }
        end
        local item = CRUMBS[i]
        chunks[#chunks + 1] = { item.icon, fg = item.fg, bold = item.bold }
        chunks[#chunks + 1] = item.name .. ' '
    end
    return chunks
end

local function width_of(chunks)
    local w = 0
    for _, chunk in ipairs(chunks) do
        w = w + vim.api.nvim_strwidth(type(chunk) == 'table' and chunk[1] or chunk)
    end
    return w
end

local never = { { 'User', pattern = 'SeamlineBenchNever' } }
local moves = { { 'User', pattern = 'SeamlineBenchMove' } }

local function seg(fields)
    fields.on = fields.on or never
    return fields
end

---Sets seamline up with the rich line.
function M.setup()
    local S = require 'seamline.segments'
    local state = M.state
    local cwd = S.cwd()
    local segments = {
        remote = seg {
            scope = 'global',
            provider = function()
                return 'devbox:42137'
            end,
            render = function(h)
                return ' \u{f0ac} ' .. h .. ' '
            end,
            hl = { fg = c.gray, bg = c.light_red, bold = true },
            priority = 65,
        },
        cwd = seg {
            scope = 'win',
            provider = function()
                return '/home/user/src/project/lua/seamline'
            end,
            fit = function(p, ctx, w)
                return ' \u{e5fe}' .. cwd.fit(p, ctx, w - 2)
            end,
            hl = { fg = c.gray, bg = c.light_red, bold = true },
            priority = 90,
            shrink = 30,
        },
        mode = seg {
            scope = 'global',
            provider = function()
                return { name = 'NORMAL', color = c.green }
            end,
            render = function(m)
                return ' ' .. m.name .. ' '
            end,
            hl = function(m)
                return { fg = c.gray, bg = m.color, bold = true }
            end,
            priority = 100,
        },
        showcmd = seg {
            scope = 'global',
            width = 8,
            provider = function()
                return c.green
            end,
            render = function()
                return { { raw = '%S' } }
            end,
            hl = function(color)
                return { fg = c.gray, bg = color, bold = true }
            end,
            priority = 95,
        },
        macro = seg {
            scope = 'global',
            provider = function()
                return 'q'
            end,
            render = function(r)
                return '  \u{f044b} recording @' .. r .. ' '
            end,
            hl = { fg = c.fg, bg = c.dark_red },
            priority = 85,
        },
        lsp = seg {
            scope = 'global',
            provider = function()
                return 'lua_ls: indexing (42%)'
            end,
            fit = function(msg, _, w)
                local full = ' ⠋ ' .. msg .. ' '
                return vim.api.nvim_strwidth(full) <= w and full or ' ⠋ '
            end,
            hl = { fg = c.fg, bg = c.gray3 },
            priority = 40,
        },
        navic = seg {
            on = moves,
            provider = function()
                return state.line
            end,
            fit = function(_, _, w)
                for from = 1, #CRUMBS do
                    local chunks = crumbs(from)
                    if width_of(chunks) <= w then
                        return chunks
                    end
                end
                return crumbs(#CRUMBS)
            end,
            hl = { fg = c.fg, bg = c.gray3 },
            priority = 35,
        },
        git = seg {
            scope = 'win',
            provider = function()
                return 'main'
            end,
            render = function(b)
                return { variants = { ' \u{f126} ' .. b .. ' ', ' \u{f126} ' } }
            end,
            hl = { fg = c.light_orange, bg = c.gray },
            priority = 50,
            shrink = 20,
        },
        asyncrun = seg {
            scope = 'global',
            provider = function()
                return 'running'
            end,
            render = function(s)
                return ' \u{f085} ' .. s .. ' '
            end,
            hl = { fg = c.gray, bg = c.red2 },
            priority = 75,
        },
        search = seg {
            scope = 'win',
            on = moves,
            provider = function()
                return { current = 3, total = 17 }
            end,
            render = function(s)
                return (' \u{f0349} %d/%d '):format(s.current, s.total)
            end,
            hl = { fg = c.gray, bg = c.orange },
            priority = 80,
        },
        oddities = seg {
            provider = function()
                return { '␣', '⇥' }
            end,
            render = function(parts)
                return '  ' .. table.concat(parts, ' ') .. '  '
            end,
            hl = { fg = c.yellow, bg = c.gray3, bold = true },
            priority = 45,
        },
        cursor = seg {
            scope = 'win',
            on = moves,
            provider = function()
                return { line = state.line, col = 12 }
            end,
            render = function(v)
                return (' \u{f245} %d,%d '):format(v.line, v.col)
            end,
            hl = { fg = c.gray, bg = c.purple3 },
            priority = 95,
        },
        percent = seg {
            scope = 'win',
            on = moves,
            provider = function()
                return (state.line % 99 + 1) .. '%'
            end,
            render = function(p)
                return ' ' .. p .. ' '
            end,
            hl = { fg = c.gray, bg = c.blue },
            transition = { { '\u{1fb9e}', ink = 'right' }, { '\u{1fb9c}', ink = 'left' } },
            priority = 60,
        },
    }
    require('seamline').setup {
        fill = c.gray,
        transitions = { left = { { '\u{e0b4}', ink = 'left' } }, right = { { '\u{e0ba}', ink = 'right' } } },
        segments = segments,
        lines = {
            {
                when = function(ctx)
                    return ctx.filetype:match '^neo%-tree' ~= nil
                end,
                left = { 'remote', 'cwd', 'mode', 'showcmd', 'macro' },
                right = { 'git', 'asyncrun', 'search' },
            },
            {
                left = { 'remote', 'cwd', 'mode', 'showcmd', 'macro', 'lsp', 'navic' },
                right = { 'git', 'asyncrun', 'search', 'oddities', 'cursor', 'percent' },
            },
        },
    }
end

---Moves the cursor: every segment that follows it is invalidated, as `CursorMoved` would.
function M.move()
    M.state.line = M.state.line + 1
    vim.api.nvim_exec_autocmds('User', { pattern = 'SeamlineBenchMove' })
end

return M
