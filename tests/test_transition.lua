local H = require 'tests.helpers'
local layout = require 'seamline.layout'
local render = require 'seamline.render'
local spec = require 'seamline.spec'
local transition = require 'seamline.transition'

local eq, expect = MiniTest.expect.equality, MiniTest.expect
local FILL = layout.FILL

local T = H.new_set { 'Transitions', 'Transitions/Terminators', 'Segment specification/Styles', 'Layout/Algorithm' }

local ARROW_RIGHT, ARROW_LEFT, THIN = '\u{e0b0}', '\u{e0b2}', '\u{e0b1}'

local function line(fields)
    return vim.tbl_extend('force', { transitions = spec.DEFAULT_TRANSITIONS, edges = false, fill = 'F' }, fields or {})
end

---A visible segment showing background `bg` and foreground `fg..` at both edges.
local function seg(group, bg, fields)
    return vim.tbl_extend('force', {
        group = group,
        bg_left = bg,
        bg_right = bg,
        fg_left = 'fg' .. bg,
        fg_right = 'fg' .. bg,
    }, fields or {})
end

local function cells(boundaries, after)
    return boundaries[after + 1].cells
end

local function cell(glyph, fg, bg, ink)
    return { glyph = glyph, fg = fg, bg = bg, ink = ink }
end

T['left group owns the boundary after'] = function()
    local b = transition.resolve({ seg('left', 'A'), seg('left', 'B'), FILL }, line())
    eq(b[2].owner, 'left')
    eq(cells(b, 1), { cell(ARROW_RIGHT, 'A', 'B', 'left') })
    eq(cells(b, 2), { cell(ARROW_RIGHT, 'B', 'F', 'left') })
end

T['right group owns the boundary before'] = function()
    local b = transition.resolve({ FILL, seg('right', 'A'), seg('right', 'B') }, line())
    eq({ b[2].owner, b[3].owner }, { 'right', 'right' })
    eq(cells(b, 1), { cell(ARROW_LEFT, 'A', 'F', 'right') })
    eq(cells(b, 2), { cell(ARROW_LEFT, 'B', 'A', 'right') })
end

T['centre boundaries mirror the sides'] = function()
    local b = transition.resolve({ FILL, seg('center', 'C', { half = 0 }), FILL }, line())
    eq(cells(b, 1), { cell(ARROW_LEFT, 'C', 'F', 'right') })
    eq(cells(b, 2), { cell(ARROW_RIGHT, 'C', 'F', 'left') })
end

T['the centre segment nearer the middle owns'] = function()
    local c1, c2, c3 =
        seg('center', 'A', { half = -1 }), seg('center', 'B', { half = 0 }), seg('center', 'C', { half = 1 })
    local b = transition.resolve({ FILL, c1, c2, c3, FILL }, line())
    eq({ b[3].owner, b[4].owner }, { 'right', 'left' })
    eq(cells(b, 2), { cell(ARROW_LEFT, 'B', 'A', 'right') })
    eq(cells(b, 3), { cell(ARROW_RIGHT, 'B', 'C', 'left') })
end

T['a boundary across the middle belongs to its left side'] = function()
    local halves = transition.halves(2)
    local b = transition.resolve(
        { FILL, seg('center', 'A', { half = halves[1] }), seg('center', 'B', { half = halves[2] }), FILL },
        line()
    )
    eq(b[3].owner, 'left')
    eq(cells(b, 2), { cell(ARROW_RIGHT, 'A', 'B', 'left') })
    -- The middle segment hidden: its neighbours meet, the left one owning.
    local hidden =
        transition.resolve({ FILL, seg('center', 'A', { half = -1 }), seg('center', 'C', { half = 1 }), FILL }, line())
    eq(hidden[3].owner, 'left')
end

T['a gap boundary belongs to the centre segment beside it'] = function()
    -- Everything left of the middle is hidden; the boundary before a right-half segment is still its own.
    local b = transition.resolve({ FILL, seg('center', 'C', { half = 1 }), FILL }, line())
    eq(cells(b, 1), { cell(ARROW_LEFT, 'C', 'F', 'right') })
end

T['halves are taken from the listed centre entries'] = function()
    eq(transition.halves(1), { 0 })
    eq(transition.halves(2), { -1, 1 })
    eq(transition.halves(3), { -1, 0, 1 })
    eq(transition.halves(4), { -1, -1, 1, 1 })
end

T['equal backgrounds use same, or nothing'] = function()
    local seq = { seg('left', 'A'), seg('left', 'A', { fg_left = 'other' }), FILL }
    eq(cells(transition.resolve(seq, line()), 1), { cell(THIN, 'fgA', 'A', 'fg') })
    local without =
        line { transitions = { left = spec.DEFAULT_TRANSITIONS.left, right = spec.DEFAULT_TRANSITIONS.right } }
    local b = transition.resolve(seq, without)
    eq({ b[2].cells, b[2].owner }, { {} })
    eq(transition.width(seq[1], seq[2], without), 0)
end

T['ink fg uses the owner foreground'] = function()
    local bar =
        line { transitions = { left = { { glyph = '|', ink = 'fg' } }, right = { { glyph = '|', ink = 'fg' } } } }
    local b = transition.resolve({ seg('left', 'A'), seg('left', 'B'), FILL, seg('right', 'C') }, bar)
    eq(cells(b, 1), { cell('|', 'fgA', 'B', 'fg') })
    eq(cells(b, 3), { cell('|', 'fgC', 'F', 'fg') })
end

T['multi-cell transitions colour each cell'] = function()
    local diagonal = { { glyph = '🮞', ink = 'right' }, { glyph = '🮜', ink = 'left' } }
    local b = transition.resolve({ FILL, seg('right', 'X'), seg('right', 'P', { transition = diagonal }) }, line())
    eq(cells(b, 2), { cell('🮞', 'P', 'X', 'right'), cell('🮜', 'X', 'P', 'left') })
    eq(transition.width(seg('right', 'X'), seg('right', 'P', { transition = diagonal }), line()), 2)
end

T["a segment's transition overrides the line's at the boundary it owns"] = function()
    local bar = { { glyph = '|', ink = 'left' } }
    local b =
        transition.resolve({ seg('left', 'A', { transition = bar }), seg('left', 'B'), seg('left', 'C'), FILL }, line())
    eq(cells(b, 1), { cell('|', 'A', 'B', 'left') })
    eq(cells(b, 2), { cell(ARROW_RIGHT, 'B', 'C', 'left') })
end

T["equal backgrounds keep the line's same over a segment's transition"] = function()
    local bar = { { glyph = '|', ink = 'left' } }
    local b = transition.resolve({ seg('left', 'A', { transition = bar }), seg('left', 'A'), FILL }, line())
    eq(cells(b, 1), { cell(THIN, 'fgA', 'A', 'fg') })
end

T['edges transition against fill when enabled'] = function()
    local seq = { seg('left', 'A'), FILL, seg('right', 'B') }
    local off = transition.resolve(seq, line())
    eq({ off[1].cells, off[4].cells }, { {}, {} })
    local on = transition.resolve(seq, line { edges = true })
    eq({ on[1].owner, on[4].owner }, { 'right', 'left' })
    eq(cells(on, 0), { cell(ARROW_LEFT, 'A', 'F', 'right') })
    eq(cells(on, 3), { cell(ARROW_RIGHT, 'B', 'F', 'left') })
end

T['an edge next to a gap has no transition'] = function()
    local b = transition.resolve({ FILL, seg('right', 'B') }, line { edges = true })
    eq(b[1].cells, {})
end

T['a zero-width gap draws both boundaries back to back'] = function()
    local b = transition.resolve({ seg('left', 'A'), FILL, seg('right', 'B') }, line())
    eq(cells(b, 1), { cell(ARROW_RIGHT, 'A', 'F', 'left') })
    eq(cells(b, 2), { cell(ARROW_LEFT, 'B', 'F', 'right') })
end

local OPEN, CLOSE = { { glyph = '\u{e0b6}', ink = 'right' } }, { { glyph = '\u{e0b4}', ink = 'left' } }
local OPEN_G, CLOSE_G = '\u{e0b6}', '\u{e0b4}'
local PILL = { left = { right = CLOSE }, center = { left = OPEN, right = CLOSE }, right = { left = OPEN } }

T['a terminator replaces the transition at the end of its group'] = function()
    local b = transition.resolve(
        { seg('left', 'A'), seg('left', 'B'), FILL, seg('right', 'C') },
        line { terminators = { left = { right = CLOSE } } }
    )
    eq(cells(b, 1), { cell(ARROW_RIGHT, 'A', 'B', 'left') })
    eq(cells(b, 2), { cell(CLOSE_G, 'B', 'F', 'left') })
    eq(cells(b, 3), { cell(ARROW_LEFT, 'C', 'F', 'right') })
end

T['a terminator follows the last visible segment of its group'] = function()
    local tl = line { terminators = { left = { right = CLOSE } } }
    -- B hidden: A is now last, and the terminator moves to it.
    local b = transition.resolve({ seg('left', 'A'), FILL, seg('right', 'C') }, tl)
    eq(cells(b, 1), { cell(CLOSE_G, 'A', 'F', 'left') })
    -- The whole group hidden: nothing is left to terminate.
    local empty = transition.resolve({ FILL, seg('right', 'C') }, tl)
    eq(cells(empty, 1), { cell(ARROW_LEFT, 'C', 'F', 'right') })
end

T['pill terminators close every group against its gaps'] = function()
    local b = transition.resolve({
        seg('left', 'A'),
        FILL,
        seg('center', 'M', { half = -1 }),
        seg('center', 'N', { half = 1 }),
        FILL,
        seg('right', 'C'),
        seg('right', 'D'),
    }, line { terminators = PILL })
    eq(cells(b, 1), { cell(CLOSE_G, 'A', 'F', 'left') })
    eq(cells(b, 2), { cell(OPEN_G, 'M', 'F', 'right') })
    eq(cells(b, 3), { cell(ARROW_RIGHT, 'M', 'N', 'left') })
    eq(cells(b, 4), { cell(CLOSE_G, 'N', 'F', 'left') })
    eq(cells(b, 5), { cell(OPEN_G, 'C', 'F', 'right') })
    eq(cells(b, 6), { cell(ARROW_LEFT, 'D', 'C', 'right') })
end

T["a terminator wins over a segment's transition only at the group end"] = function()
    local slant = { { glyph = '/', ink = 'left' } }
    local tl = line { terminators = { left = { right = CLOSE } } }
    local inner = transition.resolve({ seg('left', 'A', { transition = slant }), seg('left', 'B'), FILL }, tl)
    eq(cells(inner, 1), { cell('/', 'A', 'B', 'left') })
    local last = transition.resolve({ seg('left', 'A', { transition = slant }), FILL }, tl)
    eq(cells(last, 1), { cell(CLOSE_G, 'A', 'F', 'left') })
end

T['a terminator against an equal background yields to same'] = function()
    local b = transition.resolve({ seg('left', 'A'), seg('left', 'F'), FILL }, line { terminators = PILL })
    eq(cells(b, 2), { cell(THIN, 'fgF', 'F', 'fg') })
end

T['an outer-edge terminator draws without edges'] = function()
    local seq = { seg('left', 'A'), FILL, seg('right', 'B') }
    local b = transition.resolve(seq, line { terminators = { left = { left = OPEN }, right = { right = CLOSE } } })
    eq({ b[1].owner, b[4].owner }, { 'right', 'left' })
    eq(cells(b, 0), { cell(OPEN_G, 'A', 'F', 'right') })
    eq(cells(b, 3), { cell(CLOSE_G, 'B', 'F', 'left') })
    -- A terminator of one edge leaves the other as `edges` says.
    local one = transition.resolve(seq, line { terminators = { left = { left = OPEN } } })
    eq(one[4].cells, {})
    -- Edges on: the terminator replaces the line's transition there.
    local on = transition.resolve(seq, line { edges = true, terminators = { right = { right = CLOSE } } })
    eq(cells(on, 0), { cell(ARROW_LEFT, 'A', 'F', 'right') })
    eq(cells(on, 3), { cell(CLOSE_G, 'B', 'F', 'left') })
end

T['terminators meet back to back across a zero-width gap'] = function()
    local b = transition.resolve({ seg('left', 'A'), FILL, seg('right', 'B') }, line { terminators = PILL })
    eq(cells(b, 1), { cell(CLOSE_G, 'A', 'F', 'left') })
    eq(cells(b, 2), { cell(OPEN_G, 'B', 'F', 'right') })
end

T['a multi-cell terminator counts every cell'] = function()
    local wide = { { glyph = '(', ink = 'right' }, { glyph = ')', ink = 'left' } }
    eq(transition.width(seg('left', 'A'), FILL, line { terminators = { left = { right = wide } } }), 2)
    eq(transition.width(seg('left', 'A'), seg('left', 'B'), line { terminators = { left = { right = wide } } }), 1)
end

T['the sequence holds one gap, or two around the centre'] = function()
    local l, c, r = seg('left', 'A'), seg('center', 'B', { half = 0 }), seg('right', 'C')
    eq(transition.sequence({ l }, {}, { r }), { l, FILL, r })
    eq(transition.sequence({ l }, { c }, { r }), { l, FILL, c, FILL, r })
    eq(transition.sequence({}, {}, {}), { FILL })
end

local function identity(spec_)
    return spec_
end

T['chunk backgrounds decide the edges'] = function()
    local rendered = assert(render.content { { 'x', bg = '#111111' }, 'm', { 'y', bg = '#222222', fg = '#333333' } })
    eq(transition.edge_colors(rendered, { bg = '#999999', fg = '#ffffff' }, '#000000', identity), {
        bg_left = '#111111',
        fg_left = '#ffffff',
        bg_right = '#222222',
        fg_right = '#333333',
    })
end

T['a segment without a background inherits fill'] = function()
    local edges = transition.edge_colors(assert(render.content 'x'), { fg = '#ffffff' }, '#000000', identity)
    eq({ edges.bg_left, edges.bg_right }, { '#000000', '#000000' })
end

T['edge colours are the visible ones'] = function()
    local rendered = assert(render.content { { 'x', reverse = true } })
    local edges = transition.edge_colors(rendered, { fg = '#ffffff', bg = '#222222' }, '#000000', identity)
    eq({ edges.bg_left, edges.fg_left }, { '#ffffff', '#222222' })
    local named = transition.edge_colors(assert(render.content 'x'), { bg = 'Group' }, '#000000', function(s, which)
        return s .. ':' .. which
    end)
    eq(named.bg_left, 'Group:bg')
    local forced = transition.edge_colors(
        assert(render.content { { 'x', bg = '#111111' } }),
        {},
        nil,
        identity,
        { bg = '#444444' }
    )
    eq(forced.bg_left, '#444444')
end

---Visible sides of a generated line at the widths layout chose; colours are `c<n>`, with `c0` the fill.
local function sides(gen)
    local center = vim.tbl_filter(function(item)
        return item.group == 'center'
    end, gen.items)
    local halves = transition.halves(#center)
    local half = {}
    for k, item in ipairs(center) do
        half[item] = halves[k]
    end
    local function side(item, w)
        if not item.bgs then
            return item
        end
        local bgs = item.bgs[w]
        return {
            group = item.group,
            half = half[item],
            bg_left = 'c' .. bgs.left,
            bg_right = 'c' .. bgs.right,
            fg_left = 'fg' .. item.id,
            fg_right = 'fg' .. item.id,
            transition = item.id % 3 == 0 and { { glyph = '/', ink = 'right' }, { glyph = '/', ink = 'left' } } or nil,
        }
    end
    return side
end

local function generated(rng)
    local gen = H.random_line(rng)
    local tl = line { edges = gen.edges, fill = 'c0' }
    if rng.int(0, 1) == 1 then
        tl.transitions = { left = spec.DEFAULT_TRANSITIONS.left, right = spec.DEFAULT_TRANSITIONS.right }
    end
    -- Terminators of one or two cells on random group ends, so they change the widths layout must account for.
    tl.terminators = {}
    for _, group in ipairs { 'left', 'center', 'right' } do
        for _, end_ in ipairs { 'left', 'right' } do
            local n = rng.int(0, 2)
            if n > 0 then
                tl.terminators[group] = tl.terminators[group] or {}
                tl.terminators[group][end_] = n == 1 and CLOSE
                    or { { glyph = '(', ink = 'right' }, { glyph = ')', ink = 'left' } }
            end
        end
    end
    local side = sides(gen)
    local function boundary_width(a, b, wa, wb)
        return transition.width(side(a, wa), side(b, wb), tl)
    end
    local budget = rng.int(0, 120)
    local l = layout.solve(gen.items, budget, boundary_width)
    local by_group = { left = {}, center = {}, right = {} }
    for _, item in ipairs(gen.items) do
        local w = l.widths[item.id]
        if w then
            table.insert(by_group[item.group], side(item, w))
        end
    end
    return {
        layout = l,
        line = tl,
        seq = transition.sequence(by_group.left, by_group.center, by_group.right),
        widths = vim.tbl_values(l.widths),
    }
end

T['property: no boundary borders a hidden item'] = function()
    H.property(500, function(rng)
        local g = generated(rng)
        local boundaries = transition.resolve(g.seq, g.line)
        eq(#boundaries, #g.seq + 1)
        for k, boundary in ipairs(boundaries) do
            local a, b = g.seq[k - 1] or layout.EDGE, g.seq[k] or layout.EDGE
            local lc = (a == FILL or a == layout.EDGE) and 'c0' or a.bg_right
            local rc = (b == FILL or b == layout.EDGE) and 'c0' or b.bg_left
            if #boundary.cells > 0 then
                local own = boundary.owner == 'left' and a or b
                eq(own ~= FILL and own ~= layout.EDGE, true, { fail_reason = 'a gap or an edge owns a boundary' })
            end
            for _, c in ipairs(boundary.cells) do
                local pair = c.ink == 'left' and { lc, rc } or c.ink == 'right' and { rc, lc } or nil
                if pair then
                    eq({ c.fg, c.bg }, pair)
                end
            end
            eq(#boundary.cells, transition.width(a, b, g.line))
        end
    end)
end

T['property: the layout total is the width of the drawn line'] = function()
    H.property(500, function(rng)
        local g = generated(rng)
        local drawn = 0
        for _, boundary in ipairs(transition.resolve(g.seq, g.line)) do
            drawn = drawn + #boundary.cells
        end
        for _, w in pairs(g.layout.widths) do
            drawn = drawn + (w or 0)
        end
        eq(g.layout.total, drawn)
    end)
end

-- H.cells and H.expect_seamless, on lines written by hand in a child.
local child = H.new_child()
T['seamless check'] = MiniTest.new_set { hooks = H.child_hooks(child) }

local function draw(statusline, groups)
    child.lua(
        [[
        local statusline, groups = ...
        for name, hl in pairs(groups) do
            vim.api.nvim_set_hl(0, name, hl)
        end
        vim.o.laststatus = 2
        vim.o.statusline = statusline
    ]],
        { statusline, groups }
    )
    return H.cells(child)
end

local GROUPS = {
    StatusLine = { fg = 0xeeeeee, bg = 0x333333 },
    A = { fg = 0xffffff, bg = 0xaa0000 },
    B = { fg = 0x000000, bg = 0x0000aa },
    AB = { fg = 0xaa0000, bg = 0x0000aa },
    BA = { fg = 0x0000aa, bg = 0xaa0000 },
    Rev = { fg = 0x00aa00, bg = 0x111111, reverse = true },
    Link = { link = 'A' },
    Fg = { fg = 0x123456 },
}

T['seamless check']['cells resolve stacked, linked and reversed groups'] = function()
    local c = draw('%#A#a%#Fg#b%#Rev#c%#Link#d%#B#漢', GROUPS)
    eq(#c >= 6, true)
    eq({ c[1].text, c[1].fg, c[1].bg }, { 'a', '#ffffff', '#aa0000' })
    eq({ c[2].text, c[2].fg, c[2].bg }, { 'b', '#123456', '#333333' })
    eq({ c[3].fg, c[3].bg }, { '#111111', '#00aa00' })
    eq({ c[4].fg, c[4].bg }, { '#ffffff', '#aa0000' })
    eq({ c[5].text, c[6].text, c[6].bg }, { '漢', '', '#0000aa' })
end

local SPANS = {
    fill = '#333333',
    segments = { { name = 'a', start = 0, width = 2 }, { name = 'b', start = 3, width = 2 } },
    transitions = { { start = 2, owner = 'left', left = 1, right = 2, inks = { 'left' } } },
}

T['seamless check']['the seamless check passes a correct line'] = function()
    H.expect_seamless(draw('%#A#aa%#AB#>%#B#bb', GROUPS), SPANS)
end

T['seamless check']['the seamless check catches a wrong colour'] = function()
    local c = draw('%#A#aa%#BA#>%#B#bb', GROUPS)
    expect.error(function()
        H.expect_seamless(c, SPANS)
    end, 'transition 1 cell 1 %(column 2')
end

T['seamless check']['the seamless check reads the fill at a gap'] = function()
    local c = draw('%#A#aa%#Gap#>%*   ', vim.tbl_extend('force', GROUPS, { Gap = { fg = 0xaa0000, bg = 0x333333 } }))
    H.expect_seamless(c, {
        fill = '#333333',
        segments = { { name = 'a', start = 0, width = 2 } },
        transitions = { { start = 2, owner = 'left', left = 1, inks = { 'left' } } },
    })
    expect.error(function()
        H.expect_seamless(c, {
            fill = '#000000',
            segments = { { name = 'a', start = 0, width = 2 } },
            transitions = { { start = 2, owner = 'left', left = 1, inks = { 'left' } } },
        })
    end, 'not seamless')
end

return T
