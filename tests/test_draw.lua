local H = require 'tests.helpers'

local eq = MiniTest.expect.equality

local child = H.new_child()
local T = H.new_set({
    'Concepts',
    'Concepts/Groups',
    'Concepts/Line specification',
    'Concepts/Per-line overrides',
    'Segment specification',
    'Segment specification/Styles',
    'Segment specification/Contexts',
    'Pipeline/Draw',
    'Pipeline/Cache',
    'Errors',
    'Highlights',
}, { hooks = H.child_hooks(child) })

-- Runs first in every case: colours, a palette `c`, and notifications recorded in `_G.notes`.
local PRELUDE = [[
    vim.o.laststatus = 2
    vim.api.nvim_set_hl(0, 'StatusLine', { fg = '#d8dee9', bg = '#2e3440' })
    vim.api.nvim_set_hl(0, 'StatusLineNC', { fg = '#4c566a', bg = '#3b4252' })
    _G.c = {
        gray = '#434c5e', gray2 = '#4c566a', gray3 = '#3b4252', orange = '#d08770', light_orange = '#ebcb8b',
        red = '#bf616a', yellow = '#ebcb8b', blue = '#81a1c1', green = '#a3be8c', cyan = '#88c0d0',
    }
    _G.notes = {}
    vim.notify = function(msg, level) table.insert(_G.notes, { msg = msg, level = level }) end
]]

---Runs `code` in the child after the prelude; `setup` and `c` are in scope, the arguments are `...`.
local function setup(code, ...)
    child.lua(PRELUDE)
    return child.lua('local setup = require("seamline").setup\n' .. code, { ... })
end

local function notes()
    H.flush(child)
    return child.lua_get '_G.notes'
end

local function wins()
    return child.api.nvim_list_wins()
end

T['the first accepting line is drawn'] = function()
    setup [[
        setup {
            segments = {
                tree = { provider = function() return ' tree ' end, hl = { bg = c.orange } },
                file = { provider = function() return ' file ' end, hl = { bg = c.blue } },
            },
            lines = {
                { when = function(ctx) return ctx.filetype == 'neo-tree' end, left = { 'tree' } },
                { left = { 'file' } },
            },
        }
        vim.cmd 'vnew'
        vim.bo.filetype = 'neo-tree'
    ]]
    local tree = child.api.nvim_get_current_win()
    local other = vim.tbl_filter(function(w)
        return w ~= tree
    end, wins())[1]
    eq(H.line(child, tree).names, { 'tree' })
    eq(H.line(child, other).names, { 'file' })
end

T['a failing when counts as false'] = function()
    setup [[
        setup {
            segments = {
                first = { provider = function() return ' first ' end },
                second = { provider = function() return ' second ' end },
            },
            lines = { { when = function() error 'bad predicate' end, left = { 'first' } }, { left = { 'second' } } },
        }
    ]]
    for _ = 1, 3 do
        eq(H.line(child).names, { 'second' })
    end
    local n = notes()
    eq(#n, 1)
    H.expect_contains(n[1].msg, 'lines[1].when failed')
    H.expect_contains(n[1].msg, 'bad predicate')
end

T['each window draws its own statusline under laststatus=2'] = function()
    setup [[
        setup {
            segments = {
                file = {
                    provider = function(ctx) return ' ' .. vim.fn.fnamemodify(ctx.name, ':t') .. ' ' end,
                    hl = { bg = c.blue },
                },
            },
            lines = { { left = { 'file' } } },
        }
        vim.cmd 'edit a.txt'
        vim.cmd 'split b.txt'
    ]]
    local b, a = unpack(wins())
    eq(H.line(child, a).texts.file, ' a.txt ')
    eq(H.line(child, b).texts.file, ' b.txt ')
end

T['the budget follows laststatus'] = function()
    setup [[
        setup { segments = { x = { provider = function() return 'x' end } }, lines = { { left = { 'x' } } } }
        vim.cmd 'vsplit'
    ]]
    local win = wins()[1]
    local width = child.api.nvim_win_get_width(win)
    local narrow = H.line(child, win)
    eq({ narrow.spans.budget, #narrow.cells }, { width, width })
    child.o.laststatus = 3
    local wide = H.line(child, win)
    eq({ wide.spans.budget, #wide.cells }, { 80, 80 })
end

T['providers see exactly their scope context'] = MiniTest.new_set {
    parametrize = {
        { 'global', { 'cwd' } },
        { 'tab', { 'cwd', 'tab' } },
        { 'win', { 'cwd', 'tab', 'win' } },
        { 'buf', { 'buf', 'buftype', 'filetype', 'name' } },
    },
}
T['providers see exactly their scope context']['scope'] = function(scope, keys)
    setup(
        [[
        local scope = ...
        vim.cmd 'edit some.txt'
        _G.seen = nil
        setup {
            segments = { x = { scope = scope, provider = function(ctx) _G.seen = ctx return 'x' end } },
            lines = { { left = { 'x' } } },
        }
    ]],
        scope
    )
    eq(H.line(child).names, { 'x' })
    local seen = child.lua_get '_G.seen'
    local got = vim.tbl_keys(seen)
    table.sort(got)
    eq(got, keys)
    local cur = child.lua_get '{ win = vim.api.nvim_get_current_win(), buf = vim.api.nvim_get_current_buf() }'
    if seen.win then
        eq(seen.win, cur.win)
    end
    if seen.buf then
        eq({ seen.buf, vim.fs.basename(seen.name), seen.filetype }, { cur.buf, 'some.txt', 'text' })
    end
end

-- The example of the design's Concepts section, with stub providers; `git`'s is asynchronous and delivers at once.
local CONCEPTS = [[
    local function mode_name() return 'NORMAL' end
    local function mode_color(name) return name == 'NORMAL' and c.blue or c.green end
    local function shorten_path(path, width)
        path = vim.fn.fnamemodify(path, ':~')
        return #path <= width and path or vim.fn.pathshorten(path)
    end
    local function stub(text, bg) return { provider = function() return text end, hl = { bg = bg } } end
    setup {
        fill = 'StatusLine',
        segments = {
            mode = {
                scope = 'global',
                on = 'ModeChanged',
                provider = function(ctx) return mode_name() end,
                render = function(name) return ' ' .. name end,
                hl = function(name) return { fg = c.gray, bg = mode_color(name), bold = true } end,
                priority = 100,
            },
            cwd = {
                scope = 'win',
                on = 'DirChanged',
                provider = function(ctx) return ctx.cwd end,
                fit = function(path, ctx, width) return '  ' .. shorten_path(path, width - 3) end,
                priority = 90,
                shrink = 30,
            },
            git = {
                scope = 'win',
                key = function(ctx) return ctx.cwd end,
                on = { 'DirChanged', 'FocusGained', { 'User', pattern = 'GitHead' } },
                throttle = 5000,
                async = true,
                provider = function(ctx, done) done 'main' end,
                render = function(branch) return { variants = { '  ' .. branch .. ' ', '  ' } } end,
                hl = { fg = c.light_orange, bg = c.gray },
                priority = 20,
            },
            cursor = stub(' 1:1 ', c.cyan),
            remote = stub(' host ', c.red),
            lsp = stub(' lsp ', c.gray3),
            macro = stub(' @q ', c.orange),
            search = stub(' 1/3 ', c.yellow),
            percent = stub(' 50% ', c.gray2),
        },
        lines = {
            {
                when = function(ctx) return ctx.filetype == 'neo-tree' end,
                left = { 'cwd' },
                right = { { 'git', priority = 95 } },
            },
            {
                left = { 'remote', 'cwd', 'mode', 'lsp' },
                center = { 'macro' },
                right = { 'git', 'search', 'cursor', 'percent' },
            },
        },
    }
]]

T["the design's setup example draws"] = function()
    setup(CONCEPTS)
    -- Lets the async git run started by the first draw deliver.
    H.flush(child)
    eq(notes(), {})
    local line = H.line(child)
    eq(line.names, { 'remote', 'cwd', 'mode', 'lsp', 'macro', 'git', 'search', 'cursor', 'percent' })
    eq({ line.texts.mode, line.texts.percent }, { ' NORMAL', ' 50% ' })
    eq(#line.cells, 80)
    -- A new window in the same directory shares git's entry, so its branch shows at once.
    child.lua [[vim.cmd 'vnew' vim.bo.filetype = 'neo-tree']]
    eq(H.line(child).names, { 'cwd', 'git' })
end

T['the example line shrinks and hides by priority'] = function()
    setup(CONCEPTS)
    child.o.laststatus = 3
    local widths = {}
    for _, columns in ipairs { 80, 60, 40, 25 } do
        child.o.columns = columns
        local line = H.line(child)
        widths[#widths + 1] = #line.cells
        eq(vim.list_contains(line.names, 'mode'), true)
    end
    eq(widths, { 80, 60, 40, 25 })
end

T['diagnostics colour their counts'] = function()
    setup [[
        local severity_color = { c.red, c.yellow, c.blue }
        setup {
            segments = {
                diagnostics = {
                    on = 'DiagnosticChanged',
                    provider = function(ctx) return { 3, 1, 2 } end,
                    render = function(counts)
                        local chunks = {}
                        for severity, label in ipairs { 'E', 'W', 'I' } do
                            if counts[severity] then
                                local chunk = { ' ' .. label .. counts[severity], fg = severity_color[severity] }
                                table.insert(chunks, chunk)
                            end
                        end
                        return chunks
                    end,
                    hl = { bg = c.gray3 },
                },
            },
            lines = { { left = { 'diagnostics' } } },
        }
    ]]
    local line = H.line(child)
    eq(line.texts.diagnostics, ' E3 W1 I2')
    local colors = {}
    for i = 1, 9 do
        local cell = line.cells[i]
        colors[#colors + 1] = cell.text ~= ' ' and cell.fg or nil
        eq(cell.bg, '#3b4252')
    end
    eq(colors, { '#bf616a', '#bf616a', '#ebcb8b', '#ebcb8b', '#81a1c1', '#81a1c1' })
end

T['hl receives the value'] = function()
    setup [[
        _G.mode = 'NORMAL'
        setup {
            segments = {
                mode = {
                    scope = 'global',
                    provider = function() return _G.mode end,
                    hl = function(name) return { bg = name == 'NORMAL' and c.blue or c.green } end,
                },
            },
            lines = { { left = { 'mode' } } },
        }
    ]]
    eq(H.line(child).cells[1].bg, '#81a1c1')
    child.lua [[_G.mode = 'INSERT']]
    eq(H.line(child).cells[1].bg, '#a3be8c')
end

T['per-line overrides apply to that line only'] = function()
    setup [[
        vim.o.columns = 61
        setup {
            segments = {
                cwd = { provider = function() return (' '):rep(20) end, hl = { bg = c.gray }, priority = 90 },
                git = { provider = function() return ' main       ' end, hl = { bg = c.orange }, priority = 20 },
            },
            lines = {
                {
                    when = function(ctx) return ctx.filetype == 'neo-tree' end,
                    left = { 'cwd' },
                    right = { { 'git', priority = 95 } },
                },
                { left = { 'cwd' }, right = { 'git' } },
            },
        }
        vim.cmd 'vnew'
        vim.bo.filetype = 'neo-tree'
        vim.cmd 'vertical resize 30'
    ]]
    local tree, other = unpack(wins())
    eq(child.api.nvim_win_get_width(tree) <= 30, true)
    eq(H.line(child, tree).names, { 'git' })
    eq(H.line(child, other).names, { 'cwd' })
end

T['a forced hl dims chunks'] = function()
    setup [[
        local dim = { fg = c.gray2, bg = c.gray3, force = true }
        local diagnostics = {
            provider = function() return true end,
            render = function() return { { ' E1', fg = c.red }, { ' W2', fg = c.yellow } } end,
            hl = { bg = c.gray },
        }
        setup {
            segments = { diagnostics = diagnostics },
            lines = {
                { when = function(ctx) return not ctx.active end, left = { { 'diagnostics', hl = dim } } },
                { left = { 'diagnostics' } },
            },
        }
        vim.cmd 'split'
    ]]
    local active, inactive = unpack(wins())
    local dimmed = H.line(child, inactive)
    for i = 1, 6 do
        eq({ dimmed.cells[i].fg, dimmed.cells[i].bg }, { '#4c566a', '#3b4252' })
    end
    eq(H.line(child, active).cells[2].fg, '#bf616a')
end

T['an hl override replaces the base style but keeps chunk colours'] = function()
    setup [[
        setup {
            segments = {
                x = {
                    provider = function() return true end,
                    render = function() return { { 'a', fg = c.red }, 'b' } end,
                    hl = { fg = c.blue, bg = c.gray },
                },
            },
            lines = { { left = { { 'x', hl = { bg = c.gray3 } } } } },
        }
    ]]
    local cells = H.line(child).cells
    eq({ cells[1].fg, cells[1].bg }, { '#bf616a', '#3b4252' })
    eq({ cells[2].fg, cells[2].bg }, { '#d8dee9', '#3b4252' })
end

T['percent signs survive end to end'] = function()
    setup [[setup { segments = { x = { provider = function() return '50%' end } }, lines = { { left = { 'x' } } } }]]
    eq(H.line(child).texts.x, '50%')
end

T['a style without colours takes the fill'] = function()
    setup [[setup { segments = { x = { provider = function() return 'x' end } }, lines = { { left = { 'x' } } } }]]
    local cell = H.line(child).cells[1]
    eq({ cell.fg, cell.bg }, { '#d8dee9', '#2e3440' })
end

T['a failing provider hides its segment only'] = function()
    setup [[
        setup {
            segments = {
                a = { provider = function() return ' a ' end, hl = { bg = c.blue } },
                b = { provider = function() error 'boom' end, hl = { bg = c.red } },
                c = { provider = function() return ' c ' end, hl = { bg = c.green } },
            },
            lines = { { left = { 'a', 'b', 'c' } } },
        }
    ]]
    eq(H.line(child).names, { 'a', 'c' })
    local n = notes()
    eq(#n, 1)
    H.expect_contains(n[1].msg, 'segment b failed')
    child.cmd 'checkhealth seamline'
    local report = table.concat(child.api.nvim_buf_get_lines(0, 0, -1, false), '\n')
    H.expect_contains(report, 'setup succeeded')
    H.expect_contains(report, 'segment b failed')
    H.expect_contains(report, 'boom')
end

T['errors in render, fit and hl hide their segment'] = MiniTest.new_set {
    parametrize = {
        { "render = function() error 'in render' end", 'in render' },
        { "fit = function() error 'in fit' end", 'in fit' },
        { "hl = function() error 'in hl' end", 'in hl' },
        { 'render = function() return 42 end', 'content must be a string' },
    },
}
T['errors in render, fit and hl hide their segment']['source'] = function(field, message)
    setup(([[
        setup {
            segments = {
                ok = { provider = function() return ' ok ' end, hl = { bg = c.blue } },
                bad = { provider = function() return 'v' end, %s },
            },
            lines = { { left = { 'ok', 'bad' } } },
        }
    ]]):format(field))
    eq(H.line(child).names, { 'ok' })
    H.expect_contains(notes()[1].msg, message)
end

T['a fit that fails below its natural width hides its segment'] = function()
    setup [[
        vim.o.laststatus = 3
        vim.o.columns = 20
        setup {
            segments = {
                ok = { provider = function() return ' ok ' end, hl = { bg = c.blue } },
                bad = {
                    provider = function() return 'v' end,
                    fit = function(_, _, w)
                        if w < 100 then error 'too narrow' end
                        return ('x'):rep(30)
                    end,
                },
            },
            lines = { { left = { 'ok', 'bad' } } },
        }
    ]]
    eq(H.line(child).names, { 'ok' })
    H.expect_contains(notes()[1].msg, 'too narrow')
end

T['errors are reported once per session'] = function()
    setup [[
        setup { segments = { x = { provider = function() error 'again' end } }, lines = { { left = { 'x' } } } }
    ]]
    for _ = 1, 5 do
        H.line(child)
    end
    eq(#notes(), 1)
    -- Neovim may also draw the line on its own, so the count is at least the draws made here.
    eq(child.lua_get 'require("seamline.errors").list()[1].count' >= 5, true)
end

T['a colour-scheme change recolours the line'] = function()
    setup [[
        _G.accent = '#bf616a'
        vim.api.nvim_create_autocmd('ColorScheme', {
            callback = function() vim.api.nvim_set_hl(0, 'Accent', { bg = _G.accent }) end,
        })
        vim.api.nvim_set_hl(0, 'Accent', { bg = _G.accent })
        setup {
            segments = { x = { provider = function() return ' x ' end, hl = { bg = 'Accent' } } },
            lines = { { left = { 'x' } } },
        }
    ]]
    eq(H.line(child).cells[1].bg, '#bf616a')
    child.lua [[
        _G.accent = '#a3be8c'
        vim.cmd.colorscheme 'default'
    ]]
    eq(H.line(child).cells[1].bg, '#a3be8c')
end

T['no line, no statusline'] = function()
    setup [[
        setup {
            segments = { x = { provider = function() return 'x' end } },
            lines = { { when = function() return false end, left = { 'x' } } },
        }
    ]]
    eq(H.line(child).text, '')
end

---A random configuration as plain data, built into segments in the child.
local function generate(rng)
    local palette = { '#bf616a', '#ebcb8b', '#81a1c1', '#a3be8c', '#434c5e' }
    local function bg()
        return rng.int(0, 3) > 0 and palette[rng.int(1, #palette)] or nil
    end
    local levels = { 10, 20, 40, 60, 90 }
    local segments, line = {}, { left = {}, center = {}, right = {} }
    local n = 0
    for _, group in ipairs { 'left', 'center', 'right' } do
        for _ = 1, rng.int(0, 4) do
            n = n + 1
            local name = 's' .. n
            local variants = {}
            for v = 1, rng.int(1, 3) do
                local chunks = {}
                for _ = 1, rng.int(1, 2) do
                    chunks[#chunks + 1] = { text = (' '):rep(rng.int(1, 6 - v)) .. string.char(96 + n), bg = bg() }
                end
                variants[v] = chunks
            end
            local p = rng.int(1, #levels)
            segments[name] = { variants = variants, bg = bg(), priority = levels[p], shrink = levels[rng.int(1, p)] }
            table.insert(line[group], name)
        end
    end
    local transitions = rng.pick {
        'default',
        { left = { { glyph = '>', ink = 'left' } }, right = { { glyph = '<', ink = 'right' } } },
        {
            left = { { glyph = '/', ink = 'left' }, { glyph = '/', ink = 'right' } },
            right = { { glyph = '<', ink = 'right' } },
            same = { { glyph = '|', ink = 'fg' } },
        },
    }
    line.transitions = transitions ~= 'default' and transitions or nil
    if rng.int(0, 1) == 1 then
        line.terminators = {}
        for _, group in ipairs { 'left', 'center', 'right' } do
            line.terminators[group] = {
                left = rng.int(0, 1) == 1 and { { glyph = '(', ink = 'right' } } or nil,
                right = rng.int(0, 1) == 1 and { { glyph = ')', ink = 'left' }, { glyph = ']', ink = 'right' } } or nil,
            }
        end
    end
    line.edges = rng.int(0, 1) == 1
    line.fill = rng.int(0, 1) == 1 and 'StatusLine' or palette[rng.int(1, #palette)]
    if n == 0 then
        segments.s0 = { variants = { { { text = 'z' } } }, priority = 50, shrink = 50 }
        line.left = { 's0' }
    end
    return { segments = segments, line = line }
end

local BUILD = [[
    local data = ...
    local segments = {}
    for name, s in pairs(data.segments) do
        segments[name] = {
            provider = function() return true end,
            render = function()
                local variants = {}
                for i, v in ipairs(s.variants) do
                    local chunks = {}
                    for j, ch in ipairs(v) do
                        chunks[j] = { ch.text, bg = ch.bg }
                    end
                    variants[i] = chunks
                end
                return { variants = variants }
            end,
            hl = s.bg and { bg = s.bg } or nil,
            priority = s.priority,
            shrink = s.shrink,
        }
    end
    -- Cells travel as { glyph, ink } tables, since tables mixing list and named fields cannot cross RPC.
    local function to_cells(cells) return vim.tbl_map(function(cell) return { cell.glyph, ink = cell.ink } end, cells) end
    if data.line.transitions then
        for side, cells in pairs(data.line.transitions) do
            data.line.transitions[side] = to_cells(cells)
        end
    end
    for _, ends in pairs(data.line.terminators or {}) do
        for side, cells in pairs(ends) do
            ends[side] = to_cells(cells)
        end
    end
    setup { segments = segments, lines = { data.line } }
]]

T['property: drawn lines are seamless'] = function()
    child.lua(PRELUDE)
    child.o.laststatus = 3
    H.property(40, function(rng)
        child.lua('local setup = require("seamline").setup\n' .. BUILD, { generate(rng) })
        eq(child.lua_get '#_G.notes', 0)
        for _ = 1, 3 do
            local columns = rng.int(12, 100)
            child.o.columns = columns
            local line = H.line(child)
            eq(#line.cells, columns)
        end
    end)
end

return T
