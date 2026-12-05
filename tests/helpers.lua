local H = {}

H.root = vim.fn.fnamemodify(debug.getinfo(1, 'S').source:sub(2), ':p:h:h')

---Creates a test set declaring the `docs/design.md` sections it covers, as heading paths such as
---`'Layout/Priorities'`.
---@param covers string[]
---@param opts? table options of `MiniTest.new_set`
function H.new_set(covers, opts)
    opts = opts or {}
    opts.data = vim.tbl_extend('force', opts.data or {}, { covers = covers })
    return MiniTest.new_set(opts)
end

---Creates a child Neovim; `H.child_hooks` restarts it before every case.
function H.new_child()
    return MiniTest.new_child_neovim()
end

---Hooks giving every case a fresh child, started with `--clean`, `tests/child_init.lua` and 80×24.
function H.child_hooks(child)
    return {
        pre_case = function()
            child.restart { '-u', H.root .. '/tests/child_init.lua' }
        end,
        post_once = child.stop,
    }
end

---The latest stable Neovim release the golden references were taken with; golden cases also run on it unasked.
H.GOLDEN_VERSION = '0.12.7'

---Skips the current case unless golden cases are asked for with `GOLDEN=1`, or the Neovim running the suite is
---`H.GOLDEN_VERSION`: a screenshot captures Neovim's own rendering, which may change between releases.
function H.skip_unless_golden()
    local v = vim.version()
    local version = ('%d.%d.%d'):format(v.major, v.minor, v.patch)
    if vim.env.GOLDEN ~= '1' and version ~= H.GOLDEN_VERSION then
        MiniTest.skip(('golden cases run on Neovim %s or with GOLDEN=1'):format(H.GOLDEN_VERSION))
    end
end

---Compares the child's screen with the case's reference under `tests/screenshots/`, writing it when missing or
---when `UPDATE_SCREENSHOTS=1`.
function H.expect_screenshot(child)
    MiniTest.expect.reference_screenshot(child.get_screenshot(), nil, { force = vim.env.UPDATE_SCREENSHOTS == '1' })
end

---Returns the entries of a 'runtimepath' value that lie under none of `roots`, comparing resolved paths.
---@param rtp string
---@param roots string[]
---@return string[]
function H.outside(rtp, roots)
    local resolved = vim.tbl_map(function(root)
        return vim.fs.normalize(vim.fn.resolve(root))
    end, roots)
    return vim.tbl_filter(function(entry)
        local path = vim.fs.normalize(vim.fn.resolve(entry))
        for _, root in ipairs(resolved) do
            if path == root or vim.startswith(path, root .. '/') then
                return false
            end
        end
        return true
    end, vim.split(rtp, ',', { trimempty = true }))
end

---Expects `str` to contain `sub` literally, printing `str` on failure.
H.expect_contains = MiniTest.new_expectation('string containing a substring', function(str, sub)
    return str:find(sub, 1, true) ~= nil
end, function(str, sub)
    return ('Substring: %s\nString:\n%s'):format(sub, str)
end)

-- Runs in the child: evaluates a window's statusline and resolves every cell's visible colours and attributes,
-- merging the stacked highlight groups Neovim reports for each section as it draws them: a group with `nocombine`
-- drops the attributes below it but keeps the colours it does not set, and `reverse` swaps the colours.
local CELLS = [[
    local win = ... or vim.api.nvim_get_current_win()
    local stl = vim.api.nvim_get_option_value('statusline', { win = win })
    if stl == '' then
        stl = vim.o.statusline
    end
    local r = vim.api.nvim_eval_statusline(stl, { winid = win, highlights = true })
    local ATTRS = { 'bold', 'italic', 'underline', 'undercurl', 'strikethrough', 'reverse' }
    local function hex(n)
        return n and ('#%06x'):format(n) or nil
    end
    local styles = {}
    for i, h in ipairs(r.highlights) do
        local merged = {}
        for _, name in ipairs(h.groups or { h.group }) do
            local def = vim.api.nvim_get_hl(0, { name = name, link = false })
            if def.nocombine then
                merged = { fg = merged.fg, bg = merged.bg, sp = merged.sp }
            end
            for k, v in pairs(def) do
                merged[k] = v
            end
        end
        local fg, bg = hex(merged.fg), hex(merged.bg)
        if merged.reverse then
            fg, bg = bg, fg
        end
        local style = { fg = fg, bg = bg, group = h.group }
        for _, a in ipairs(ATTRS) do
            if a ~= 'reverse' then
                style[a] = merged[a] == true or nil
            end
        end
        styles[i] = style
    end
    local cells, h, str = {}, 0, r.str
    for _, pos in ipairs(vim.str_utf_pos(str)) do
        while r.highlights[h + 1] and r.highlights[h + 1].start <= pos - 1 do
            h = h + 1
        end
        local char = str:sub(pos, pos + vim.str_utf_end(str, pos))
        local style = styles[h] or {}
        for k = 1, vim.api.nvim_strwidth(char) do
            local cell = vim.deepcopy(style)
            cell.text = k == 1 and char or ''
            cells[#cells + 1] = cell
        end
    end
    return cells
]]

---The cells of a window's statusline in `child`, one record per display cell: `text` (the character, or `''` for
---the second cell of a wide one), the visible `fg` and `bg` as `#rrggbb`, and attributes such as `bold`.
---@param win? integer the child's window; default its current one
---@return { text: string, fg?: string, bg?: string, group: string, bold?: boolean, italic?: boolean }[]
function H.cells(child, win)
    return child.lua(CELLS, { win })
end

---Runs every callback the child has scheduled so far, such as deferred notifications.
function H.flush(child)
    child.lua [[
        local done = false
        vim.schedule(function() done = true end)
        vim.wait(1000, function() return done end)
    ]]
end

---Replaces the child's clock with the virtual one of `tests/clock.lua`, at time 0; call before `setup`.
function H.virtual_clock(child)
    child.lua "require('tests.clock').install()"
end

---Moves the child's virtual clock forward by `ms`, firing the timers that come due in order and running what each
---schedules before the next fires.
---@param ms integer
function H.advance(child, ms)
    child.lua("require('tests.clock').advance(...)", { ms })
end

---Runs the child's event loop until no callback scheduled since `H.virtual_clock` remains.
function H.settle(child)
    child.lua "require('tests.clock').settle()"
end

---Creates a fake async provider in the child, `_G.fakes[name].provider`, from `tests/fake.lua`.
---@param name string
function H.fake_provider(child, name)
    child.lua("_G.fakes = _G.fakes or {} _G.fakes[...] = require('tests.fake').new()", { name })
end

---The calls of fake provider `name` so far, each `{ ctx, killed, in_draw }`.
---@param name string
---@return { ctx: table, killed: boolean, in_draw: boolean }[]
function H.fake_calls(child, name)
    return child.lua(
        [[return vim.tbl_map(function(c)
            return { ctx = c.ctx, killed = c.killed, in_draw = c.in_draw }
        end, _G.fakes[...].calls)]],
        { name }
    )
end

---Completes call `i` of fake provider `name` with `value`, and settles.
---@param name string
---@param i integer
---@param value any
function H.complete(child, name, i, value)
    child.lua('local name, i, value = ... _G.fakes[name].calls[i].done(value)', { name, i, value })
    H.settle(child)
end

---Fails call `i` of fake provider `name` with `err`, and settles.
---@param name string
---@param i integer
---@param err any
function H.fail(child, name, i, err)
    child.lua('local name, i, err = ... _G.fakes[name].calls[i].done(nil, err)', { name, i, err })
    H.settle(child)
end

---@class seamline.test.Line
---@field cells table[] from `H.cells`
---@field spans? seamline.Spans from `seamline.debug`; nil when the window drew no line
---@field text string
---@field names string[] the visible segments, in line order
---@field texts table<string, string> each visible segment's text

---Draws window `win`'s statusline in `child`, checks that it is seamless, and returns what it shows.
---@param win? integer default the child's current window
---@return seamline.test.Line
function H.line(child, win)
    win = win or child.api.nvim_get_current_win()
    -- One request, so no redraw of the child's own, after an async value arrived, replaces the spans in between.
    local drawn = child.lua(
        'local cells = (function(...) ' .. CELLS .. ' end)(...) return { cells, require("seamline.debug").last(...) }',
        { win }
    )
    local cells, spans = drawn[1], drawn[2]
    if spans == vim.NIL then
        spans = nil
    end
    local function text(from, to)
        local parts = {}
        for i = from, to do
            parts[#parts + 1] = cells[i].text
        end
        return table.concat(parts)
    end
    local line = { cells = cells, spans = spans, text = text(1, #cells), names = {}, texts = {} }
    if spans then
        H.expect_seamless(cells, spans)
        for _, s in ipairs(spans.segments) do
            line.names[#line.names + 1] = s.name
            line.texts[s.name] = text(s.start + 1, s.start + s.width)
        end
    end
    return line
end

---@class seamline.test.Spans spans of a drawn line; columns are 0-based
---@field fill? string the fill colour, the neighbour at gaps and edges
---@field segments { name: string, start: integer, width: integer }[]
---@field transitions seamline.test.TransitionSpan[]

---@class seamline.test.TransitionSpan
---@field start integer
---@field owner 'left'|'right'
---@field left? integer index into `segments`; nil: the fill
---@field right? integer
---@field inks ('left'|'right'|'fg')[]

---Checks every transition of a drawn line against the cells around it: an `ink = 'left'` cell is drawn in the
---background of its left neighbour over that of its right one, `'right'` the reverse, and `'fg'` in the owner's
---foreground over the other neighbour's background. A neighbour is the edge cell of a segment span, or the line's
---fill where the transition borders a gap or an edge.
---@param cells table[] from `H.cells`
---@param spans seamline.test.Spans
function H.expect_seamless(cells, spans)
    local problems = {}
    local function edge(index, side)
        local seg = spans.segments[index]
        local cell = cells[side == 'last' and seg.start + seg.width or seg.start + 1]
        return cell or {}
    end
    for t, tr in ipairs(spans.transitions) do
        local left = tr.left and edge(tr.left, 'last') or { bg = spans.fill }
        local right = tr.right and edge(tr.right, 'first') or { bg = spans.fill }
        local owner, other = left, right
        if tr.owner == 'right' then
            owner, other = right, left
        end
        for k, ink in ipairs(tr.inks) do
            local cell = cells[tr.start + k] or {}
            local want
            if ink == 'left' then
                want = { left.bg, right.bg }
            elseif ink == 'right' then
                want = { right.bg, left.bg }
            else
                want = { owner.fg, other.bg }
            end
            if cell.fg ~= want[1] or cell.bg ~= want[2] then
                local fmt = 'transition %d cell %d (column %d, %q, ink %s): fg/bg %s/%s, want %s/%s'
                problems[#problems + 1] = fmt:format(
                    t,
                    k,
                    tr.start + k - 1,
                    cell.text or '',
                    ink,
                    tostring(cell.fg),
                    tostring(cell.bg),
                    tostring(want[1]),
                    tostring(want[2])
                )
            end
        end
    end
    if #problems > 0 then
        error('line is not seamless:\n' .. table.concat(problems, '\n'), 2)
    end
end

---A deterministic random generator (Park–Miller), identical on every platform and Lua implementation.
---Seeded from `seed`, else from `$SEED`, else 1.
---@param seed? integer
function H.rng(seed)
    seed = seed or tonumber(vim.env.SEED) or 1
    local state = seed % 2147483646 + 1
    local rng = { seed = seed }
    ---A random integer in [a, b].
    function rng.int(a, b)
        state = state * 48271 % 2147483647
        return a + state % (b - a + 1)
    end
    function rng.pick(list)
        return list[rng.int(1, #list)]
    end
    return rng
end

---Runs `check(rng, i)` for `n` generated cases from one generator; a failure names the case and the seed that
---reproduces it.
---@param n integer
---@param check fun(rng: table, i: integer)
function H.property(n, check)
    local rng = H.rng()
    for i = 1, n do
        local ok, err = pcall(check, rng, i)
        if not ok then
            error(('%s\n(generated case %d of %d; reproduce with SEED=%d)'):format(err, i, n, rng.seed), 0)
        end
    end
end

---A layout `fit` over fixed widths, widest first: the widest no wider than the target, else the narrowest.
---@param list integer[]
function H.forms(list)
    return function(width)
        for _, w in ipairs(list) do
            if w <= width then
                return w
            end
        end
        return list[#list]
    end
end

---Generates a line of layout items in line order, with random groups, widths, forms and levels, and a background
---at each edge for every width an item can take, so neighbours may match at one width and differ at another.
---The boundary function costs `same` cells between equal backgrounds and `differ` between different ones, and
---so depends on the widths chosen. Each item lists the widths it can take in `allowed`, widest first, and their
---edge backgrounds in `bgs[width]`, where 0 is the fill.
---@return { items: seamline.LayoutItem[], boundary_width: seamline.BoundaryWidth, edges: boolean }
function H.random_line(rng)
    local layout = require 'seamline.layout'
    local levels = { 0, 10, 20, 30, 40, 50, 60, 70, 80, 90, 100 }
    local items = {}
    for _, group in ipairs { 'left', 'center', 'right' } do
        for _ = 1, rng.int(0, 4) do
            local natural = rng.int(1, 30)
            local widths = { natural }
            local form = rng.int(1, 3)
            if form == 2 then -- variants
                for _ = 1, rng.int(1, 3) do
                    widths[#widths + 1] = rng.int(1, natural)
                end
            elseif form == 3 then -- adaptive, in steps down to a minimum
                local minimum, step = rng.int(1, natural), rng.int(1, 3)
                for w = natural - step, minimum + 1, -step do
                    widths[#widths + 1] = w
                end
                widths[#widths + 1] = minimum
            end
            table.sort(widths, function(a, b)
                return a > b
            end)
            local allowed = {}
            for _, w in ipairs(widths) do
                if w ~= allowed[#allowed] then
                    allowed[#allowed + 1] = w
                end
            end
            local p = rng.int(1, #levels)
            local bgs = {}
            for _, w in ipairs(allowed) do
                bgs[w] = { left = rng.int(1, 3), right = rng.int(1, 3) }
            end
            items[#items + 1] = {
                id = #items + 1,
                group = group,
                natural = allowed[1],
                minimum = allowed[#allowed],
                allowed = allowed,
                fit = H.forms(allowed),
                shrink = levels[rng.int(1, p)],
                priority = levels[p],
                bgs = bgs,
            }
        end
    end
    local same, differ, edges = rng.int(0, 1), rng.int(1, 2), rng.int(0, 1) == 1
    local function boundary_width(a, b, wa, wb)
        if a == layout.EDGE or b == layout.EDGE then
            local other = a == layout.EDGE and b or a
            return (edges and other ~= layout.FILL) and differ or 0
        end
        local bg_a = a == layout.FILL and 0 or a.bgs[wa].right
        local bg_b = b == layout.FILL and 0 or b.bgs[wb].left
        return bg_a == bg_b and same or differ
    end
    return { items = items, boundary_width = boundary_width, edges = edges }
end

return H
