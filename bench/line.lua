-- The baseline line the budgets are measured on: fifteen segments built from the core library, with fake values in
-- place of the editor state they read, so a measurement depends only on seamline's own work.
--
-- The line is pinned. Numbers recorded in commits and pull requests are only comparable while it stays the same, so
-- a change to it, however small, bumps `M.VERSION`, which every report prints, and is a commit of its own.

local M = {}

M.NAME = 'core-15'
M.VERSION = 1

-- Wide enough for every segment at its natural width, 199 cells, so the wide scenarios measure no shedding.
M.COLUMNS = 200
-- A budget that sheds and refills at several levels.
M.NARROW = 80

---The value of the slot `cursor` and the non-slot `file`, changed by the scenarios that need a new version.
M.state = { line = 1, file = 1 }

local function fixed(text, bg, priority)
    return {
        on = {},
        provider = function()
            return text
        end,
        hl = { bg = bg },
        priority = priority,
    }
end

---Sets seamline up with the bench line; `root` is where `seamline` is loaded from.
function M.setup()
    local S = require 'seamline.segments'
    local never = { { 'User', pattern = 'SeamlineBenchNever' } }
    local state = M.state
    local function fake(segment, value, fields)
        segment.provider = type(value) == 'function' and value or function()
            return value
        end
        segment.on = never
        segment.async = nil
        return vim.tbl_extend('force', segment, fields or {})
    end
    local paths = { '/home/user/src/project/lua/seamline/compose.lua', '/home/user/src/project/lua/seamline/init.lua' }
    local segments = {
        mode = fake(S.mode(), 'NORMAL', { hl = { fg = '#2e3440', bg = '#81a1c1', bold = true } }),
        cwd = fake(S.cwd { hl = { bg = '#4c566a' }, priority = 70, shrink = 30 }, '/home/user/src/project'),
        file = fake(S.file { hl = { bg = '#434c5e' }, priority = 80, shrink = 40 }, function()
            return { path = paths[state.file % 2 + 1], modified = true, readonly = false }
        end),
        git = fake(S.git { hl = { fg = '#d08770', bg = '#3b4252' }, priority = 20 }, 'main'),
        diagnostics = fake(S.diagnostics { hl = { bg = '#3b4252' } }, { 2, 5, 1 }),
        lsp = fake(
            S.lsp { hl = { bg = '#4c566a' }, priority = 30 },
            { message = 'lua_ls: indexing 42/120', frame = '⠋' }
        ),
        search = fake(S.search { hl = { bg = '#5e81ac' } }, { current = 3, total = 17 }),
        macro = fake(S.macro { hl = { bg = '#bf616a' } }, 'q'),
        showcmd = S.showcmd { hl = { bg = '#3b4252' } },
        cursor = fake(S.cursor { hl = { bg = '#88c0d0', fg = '#2e3440' }, priority = 90 }, function()
            return { line = state.line, col = 12 }
        end),
        percent = S.percent { hl = { bg = '#81a1c1', fg = '#2e3440' }, priority = 60 },
        encoding = fixed(' utf-8 ', '#434c5e', 25),
        format = fixed(' unix ', '#434c5e', 25),
        filetype = fixed(' lua ', '#4c566a', 35),
        spaces = fixed(' ␣4 ', '#4c566a', 15),
    }
    require('seamline').setup {
        segments = segments,
        lines = {
            {
                left = { 'mode', 'cwd', 'file', 'git', 'lsp' },
                center = { 'macro', 'diagnostics' },
                right = { 'search', 'showcmd', 'spaces', 'encoding', 'format', 'filetype', 'cursor', 'percent' },
            },
        },
    }
    return segments
end

return M
