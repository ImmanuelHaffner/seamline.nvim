-- Lines for special windows: file trees, oil.nvim, quickfix and location lists, terminals and help. Each line matches
-- its windows with `when`, so the table's lines go before those of the main configuration, and its segments beside
-- them:
--
--     local opts = <the main configuration>
--     local special = <this table>
--     opts.segments = vim.tbl_extend('error', opts.segments, special.segments)
--     opts.lines = vim.list_extend(vim.list_extend({}, special.lines), opts.lines)
--     opts.override_local = true -- quickfix windows set their own 'statusline'
--     require('seamline').setup(opts)
--
-- Colours are Nord.
local C = {
    dark = '#2e3440',
    bg2 = '#434c5e',
    fg = '#d8dee9',
    green = '#a3be8c',
    yellow = '#ebcb8b',
    purple = '#b48ead',
    frost = '#88c0d0',
}

local TREES = { ['neo-tree'] = true, NvimTree = true }

---Content: a bold label on the segment's colour, then `text` on a darker background.
local function labelled(label, text, fg)
    return {
        { ' ' .. label .. ' ', fg = C.dark, bold = true },
        { ' ' .. text .. ' ', fg = fg or C.fg, bg = C.bg2 },
    }
end

return {
    segments = {
        tree = {
            scope = 'win',
            on = 'DirChanged',
            provider = function(ctx)
                return ctx.cwd
            end,
            fit = function(cwd, _, width)
                local path = vim.fn.fnamemodify(cwd, ':~')
                local room = width - 2
                if vim.api.nvim_strwidth(path) > room then
                    path = '…' .. vim.fn.strcharpart(path, vim.fn.strchars(path) - math.max(room - 1, 1))
                end
                return ' ' .. path .. ' '
            end,
            hl = { fg = C.dark, bg = C.green, bold = true },
            priority = 90,
        },
        oil = {
            on = { 'BufEnter', 'BufFilePost' },
            provider = function(ctx)
                local dir = ctx.name:match '^oil://(.*)$'
                return dir and vim.fn.fnamemodify(dir, ':~') or nil
            end,
            render = function(dir)
                return labelled('OIL', dir)
            end,
            hl = { fg = C.dark, bg = C.green },
            priority = 90,
        },
        quickfix = {
            scope = 'win',
            on = { 'BufWinEnter', 'WinEnter', 'QuickFixCmdPost' },
            provider = function(ctx)
                local info = vim.fn.getwininfo(ctx.win)[1]
                if not info or info.quickfix == 0 then
                    return nil
                end
                local what = { title = 0, size = 0 }
                local list = info.loclist == 1 and vim.fn.getloclist(ctx.win, what) or vim.fn.getqflist(what)
                return { loclist = info.loclist == 1, title = list.title, size = list.size }
            end,
            render = function(q)
                local label = q.loclist and 'LOCLIST' or 'QUICKFIX'
                local count = q.size == 1 and ' 1 item' or (' %d items'):format(q.size)
                return {
                    variants = {
                        labelled(label, (q.title ~= '' and q.title .. ' ·' or '') .. count, C.fg),
                        labelled(label, vim.trim(count), C.fg),
                    },
                }
            end,
            hl = { fg = C.dark, bg = C.yellow },
            priority = 90,
        },
        terminal = {
            on = { 'TermOpen', 'BufEnter', 'TermClose' },
            -- Neovim updates `b:term_title` without an event, so the segment polls while a terminal is shown.
            every = function(term)
                return term and 1000 or nil
            end,
            provider = function(ctx)
                if ctx.buftype ~= 'terminal' then
                    return nil
                end
                local b = vim.b[ctx.buf]
                return { title = b.term_title or ctx.name, job = b.terminal_job_id }
            end,
            render = function(t)
                local label = t.job and ('TERM %d'):format(t.job) or 'TERM'
                return { variants = { labelled(label, t.title), { { ' ' .. label .. ' ', bold = true } } } }
            end,
            hl = { fg = C.dark, bg = C.frost },
            priority = 90,
        },
        help = {
            on = { 'BufEnter', 'FileType' },
            provider = function(ctx)
                if ctx.buftype ~= 'help' then
                    return nil
                end
                return vim.fn.fnamemodify(ctx.name, ':t:r')
            end,
            render = function(topic)
                return labelled('HELP', topic)
            end,
            hl = { fg = C.dark, bg = C.purple },
            priority = 90,
        },
    },
    lines = {
        {
            when = function(ctx)
                return TREES[ctx.filetype] == true
            end,
            left = { 'tree' },
        },
        {
            when = function(ctx)
                return ctx.filetype == 'oil'
            end,
            left = { 'oil' },
        },
        {
            when = function(ctx)
                return ctx.filetype == 'qf'
            end,
            left = { 'quickfix' },
        },
        {
            when = function(ctx)
                return ctx.buftype == 'terminal'
            end,
            left = { 'terminal' },
        },
        {
            when = function(ctx)
                return ctx.buftype == 'help'
            end,
            left = { 'help' },
        },
    },
}
