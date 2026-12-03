local H = require 'tests.helpers'
local layout = require 'seamline.layout'

local eq = MiniTest.expect.equality

local T = H.new_set { 'Concepts/Groups', 'Layout', 'Layout/Priorities', 'Layout/Algorithm', 'Layout/Examples' }

local function none()
    return 0
end

local function seg(id, group, fit, natural, minimum, shrink, priority)
    return {
        id = id,
        group = group,
        fit = fit,
        natural = natural,
        minimum = minimum,
        shrink = shrink,
        priority = priority,
    }
end

local function fixed(id, group, width, priority)
    return seg(id, group, H.forms { width }, width, width, priority, priority)
end

local function variants(id, group, list, shrink, priority)
    return seg(id, group, H.forms(list), list[1], list[#list], shrink, priority)
end

local function adaptive(id, group, min, max, shrink, priority)
    return seg(id, group, function(width)
        return math.max(min, math.min(max, width))
    end, max, min, shrink, priority)
end

local function solve(items, budget, boundary_width)
    return layout.solve(items, budget, boundary_width or none)
end

-- The line of the design's examples; transitions are left out of the arithmetic.
local function example(cwd_shrink)
    return {
        fixed('mode', 'left', 8, 100),
        variants('cwd', 'left', { 40, 33, 26, 19, 11 }, cwd_shrink or 30, 90),
        adaptive('lsp', 'left', 8, 30, 40, 40),
        variants('git', 'right', { 12, 3 }, 20, 20),
        fixed('cursor', 'right', 10, 60),
    }
end

---Wraps each item's fit to record the targets it is asked for.
local function spy(items)
    local asked = {}
    for _, item in ipairs(items) do
        local fit = item.fit
        asked[item.id] = {}
        item.fit = function(width)
            table.insert(asked[item.id], width)
            return fit(width)
        end
    end
    return asked
end

T['the example line is 100 cells at natural width'] = function()
    local l = solve(example(), 100)
    eq(l.widths, { mode = 8, cwd = 40, lsp = 30, git = 12, cursor = 10 })
    eq(l.total, 100)
end

T['budget 95 sheds git to its icon'] = function()
    local items = example()
    local asked = spy(items)
    local l = solve(items, 95)
    eq(l.widths, { mode = 8, cwd = 40, lsp = 30, git = 3, cursor = 10 })
    eq(l.total, 91)
    eq(asked.git[1], 7)
end

T["budget 85 shrinks cwd and refills git's icon"] = function()
    local items = example()
    local asked = spy(items)
    local l = solve(items, 85)
    eq(l.widths, { mode = 8, cwd = 33, lsp = 30, git = 3, cursor = 10 })
    eq(l.total, 84)
    eq(asked.cwd[1], 37)
end

T['budget 60 leaves lsp untouched'] = function()
    local items = example()
    local asked = spy(items)
    local l = solve(items, 60)
    eq(l.widths, { mode = 8, cwd = 11, lsp = 30, git = false, cursor = 10 })
    eq(l.total, 59)
    eq(asked.cwd[1], 12)
    eq(asked.lsp, {})
end

T['default shrink trades the breadcrumb for the path'] = function()
    local l = solve(example(90), 60)
    eq(l.widths, { mode = 8, cwd = 40, lsp = false, git = false, cursor = 10 })
    eq(l.total, 58)
end

T['a shared level splits by slack and refills the fine segment'] = function()
    local items = example(40)
    local asked = spy(items)
    local l = solve(items, 74)
    eq(l.widths, { mode = 8, cwd = 26, lsp = 30, git = false, cursor = 10 })
    eq(l.total, 74)
    eq({ asked.cwd[1], asked.lsp[1] }, { 32, 24 })
end

T['a line that fits calls no fit'] = function()
    local items = example()
    local asked = spy(items)
    solve(items, 100)
    eq(asked, { mode = {}, cwd = {}, lsp = {}, git = {}, cursor = {} })
end

T['layout stops at the first level that fits'] = function()
    local l = solve({
        adaptive('a', 'left', 1, 10, 10, 10),
        adaptive('b', 'left', 1, 10, 20, 20),
        adaptive('c', 'right', 1, 10, 30, 30),
    }, 15)
    eq(l.widths, { a = false, b = 5, c = 10 })
end

T['shrinking precedes hiding within a level'] = function()
    local l = solve({ adaptive('a', 'left', 1, 20, 40, 90), fixed('b', 'left', 5, 40) }, 20)
    eq(l.widths, { a = 15, b = 5 })
end

T['the farthest item hides first'] = function()
    local left = solve({ fixed('l1', 'left', 10, 10), fixed('l2', 'left', 10, 10), fixed('r', 'right', 10, 100) }, 20)
    eq(left.widths, { l1 = 10, l2 = false, r = 10 })
    local right = solve({ fixed('l', 'left', 10, 100), fixed('r1', 'right', 10, 10), fixed('r2', 'right', 10, 10) }, 20)
    eq(right.widths, { l = 10, r1 = false, r2 = 10 })
    local center = { fixed('c1', 'center', 5, 10), fixed('c2', 'center', 5, 10), fixed('c3', 'center', 5, 10) }
    eq(solve(center, 10).widths, { c1 = 5, c2 = 5, c3 = false })
    eq(solve(center, 5).widths, { c1 = false, c2 = 5, c3 = false })
end

T['hiding frees the transition the segment owns'] = function()
    local function between_segments(a, b)
        return (a.group and b.group) and 1 or 0
    end
    local items = { fixed('a', 'left', 5, 100), fixed('b', 'left', 5, 10), fixed('c', 'left', 5, 100) }
    eq(solve(items, 17, between_segments).total, 17)
    local l = solve(items, 11, between_segments)
    eq(l.widths, { a = 5, b = false, c = 5 })
    eq(l.total, 11)
end

T['proportional shares sum to the deficit'] = function()
    eq(layout.shares(7, { 10, 20, 30 }), { 1, 2, 4 })
    eq(layout.shares(2, { 1, 1, 1 }), { 1, 1, 0 })
    eq(layout.shares(0, { 3, 4 }), { 0, 0 })
    local l = solve({
        adaptive('a', 'left', 1, 11, 10, 10),
        adaptive('b', 'left', 1, 21, 10, 10),
        adaptive('c', 'right', 1, 31, 10, 10),
    }, 56)
    eq(l.widths, { a = 10, b = 19, c = 27 })
    eq(l.total, 56)
end

T['refill shows a hidden item whose minimum fits, even past a nearer one'] = function()
    local l = solve({ fixed('a', 'left', 10, 100), fixed('b', 'left', 6, 10), fixed('c', 'left', 2, 10) }, 14)
    eq(l.widths, { a = 10, b = false, c = 2 })
    eq(l.total, 12)
end

T['refill shows a hidden item at the widest fit the surplus allows'] = function()
    -- Level 10 hides `b` (adaptive 2..20); shrinking `a` at level 20 frees more than needed, and `b` returns at 6.
    local l = solve({ variants('a', 'left', { 30, 10 }, 20, 100), adaptive('b', 'left', 2, 20, 10, 10) }, 16)
    eq(l.widths, { a = 10, b = 6 })
    eq(l.total, 16)
end

T['sides count their boundaries'] = function()
    local function with_fill(a, b)
        return (a == layout.FILL or b == layout.FILL) and 1 or 0
    end
    local l =
        solve({ fixed('l', 'left', 20, 50), fixed('c', 'center', 3, 50), fixed('r', 'right', 1, 50) }, 60, with_fill)
    eq({ l.left, l.center, l.right, l.total, l.has_center }, { 21, 5, 2, 28, true })
end

T['window centring and gap fallback'] = function()
    local items = { fixed('l', 'left', 20, 50), fixed('c', 'center', 3, 50), fixed('r', 'right', 1, 50) }
    local l = solve(items, 60)
    -- On the window's axis the centre starts at column 28; in the gap, as %= centres, at 38.
    eq(layout.place(l, 60, 'window'), { left_gap = 8, right_gap = 28 })
    eq(layout.place(l, 60, 'gap'), { left_gap = 18, right_gap = 18 })
    items[1] = fixed('l', 'left', 40, 50)
    eq(layout.place(solve(items, 60), 60, 'window'), { left_gap = 8, right_gap = 8 })
end

T['the centre centres with its transitions'] = function()
    local function with_fill(a, b)
        return (a == layout.FILL or b == layout.FILL) and 1 or 0
    end
    local items = { fixed('l', 'left', 20, 50), fixed('c', 'center', 3, 50), fixed('r', 'right', 1, 50) }
    eq(layout.place(solve(items, 60, with_fill), 60, 'window'), { left_gap = 6, right_gap = 26 })
end

T['a line without a centre has one gap'] = function()
    local l = solve({ fixed('l', 'left', 10, 50), fixed('r', 'right', 5, 50) }, 30)
    eq(l.has_center, false)
    eq(layout.place(l, 30, 'window'), { left_gap = 15 })
    local hidden_center = solve({ fixed('l', 'left', 10, 50), fixed('c', 'center', 5, 10) }, 12)
    eq(layout.place(hidden_center, 12, 'window'), { left_gap = 2 })
end

T['centring never sheds'] = function()
    local l = solve({ fixed('l', 'left', 50, 10), fixed('c', 'center', 6, 10) }, 60)
    eq(l.widths, { l = 50, c = 6 })
    eq(layout.place(l, 60, 'window'), { left_gap = 2, right_gap = 2 })
end

-- `mode` is orange; `git` is grey at its natural width and shows its icon on orange when narrow. The line sets
-- no `same`, so the boundary between them is one cell where they differ and none where they match.
local function width_dependent(wide_bg, narrow_bg)
    local items = { fixed('mode', 'left', 8, 100), variants('git', 'left', { 12, 3 }, 20, 20) }
    local bgs = { mode = { [8] = 'orange' }, git = { [12] = wide_bg, [3] = narrow_bg } }
    local function boundary_width(a, b, wa, wb)
        local lc = a.id and bgs[a.id][wa] or 'fill'
        local rc = b.id and bgs[b.id][wb] or 'fill'
        return (a == layout.EDGE or b == layout.EDGE or lc == rc) and 0 or 1
    end
    return items, boundary_width
end

T['a boundary is counted at the widths layout chooses'] = function()
    -- Natural: 8 + 1 + 12 + 1 = 22. The icon matches mode, so its boundary vanishes: 8 + 3 + 1 = 12.
    local items, bw = width_dependent('grey', 'orange')
    local l = solve(items, 20, bw)
    eq(l.widths, { mode = 8, git = 3 })
    eq(l.total, 12)
end

T['a narrower form whose boundary grows is still counted exactly'] = function()
    -- Natural: 8 + 0 + 12 + 1 = 21. The grey icon needs a transition: 8 + 1 + 3 + 1 = 13.
    local items, bw = width_dependent('orange', 'grey')
    local fits = solve(items, 13, bw)
    eq({ fits.widths, fits.total }, { { mode = 8, git = 3 }, 13 })
    -- One cell less, and the icon does not fit with its transition, so git goes.
    local hidden = solve(items, 12, bw)
    eq({ hidden.widths, hidden.total }, { { mode = 8, git = false }, 9 })
end

T['refill keeps a width whose boundaries would overflow'] = function()
    -- Natural 14 in 13 cells: `a` sheds to 4 (total 7). Refill could grow it back to 10 by width alone, 13 cells,
    -- but its boundary with `b` then turns two cells wide, 14, so it keeps 4.
    local items = { variants('a', 'left', { 10, 4 }, 10, 100), fixed('b', 'left', 2, 100) }
    local function boundary_width(a, b, wa)
        if a.id == 'a' and b.id == 'b' then
            return wa == 10 and 2 or 1
        end
        return 0
    end
    local l = solve(items, 13, boundary_width)
    eq({ l.widths, l.total }, { { a = 4, b = 2 }, 7 })
end

---Recounts a layout's total from its widths alone, independently of the solver.
local function recount(line, widths)
    local seq = { layout.EDGE }
    local function push(group)
        local any = false
        for _, item in ipairs(line.items) do
            if item.group == group and widths[item.id] then
                seq[#seq + 1] = item
                any = true
            end
        end
        return any
    end
    push 'left'
    seq[#seq + 1] = layout.FILL
    if push 'center' then
        seq[#seq + 1] = layout.FILL
    end
    push 'right'
    seq[#seq + 1] = layout.EDGE
    local total = 0
    for k, el in ipairs(seq) do
        total = total + (el.id and widths[el.id] or 0)
        if k > 1 then
            local prev = seq[k - 1]
            total = total
                + line.boundary_width(prev, el, prev.id and widths[prev.id] or nil, el.id and widths[el.id] or nil)
        end
    end
    return total
end

local function naturals(line)
    local widths = {}
    for _, item in ipairs(line.items) do
        widths[item.id] = item.natural
    end
    return widths
end

---A generated line and a budget from nothing to a little more than its natural width.
local function generate(rng)
    local line = H.random_line(rng)
    return line, rng.int(0, recount(line, naturals(line)) + 5)
end

T['property: the line fits its budget'] = function()
    H.property(500, function(rng)
        local line, budget = generate(rng)
        local l = layout.solve(line.items, budget, line.boundary_width)
        eq(l.total <= budget, true, { fail_reason = ('total %d over budget %d'):format(l.total, budget) })
        eq(l.total, recount(line, l.widths))
    end)
end

T['property: layout is deterministic'] = function()
    H.property(500, function(rng)
        local line, budget = generate(rng)
        eq(layout.solve(line.items, budget, line.boundary_width), layout.solve(line.items, budget, line.boundary_width))
    end)
end

T['property: every width is one the segment can take'] = function()
    H.property(500, function(rng)
        local line, budget = generate(rng)
        local l = layout.solve(line.items, budget, line.boundary_width)
        for _, item in ipairs(line.items) do
            local w = l.widths[item.id]
            if w ~= false then
                eq(
                    vim.list_contains(item.allowed, w),
                    true,
                    { fail_reason = ('width %s of item %d'):format(w, item.id) }
                )
            end
        end
    end)
end

T['property: a line that fits keeps every segment whole'] = function()
    H.property(500, function(rng)
        local line, budget = generate(rng)
        if recount(line, naturals(line)) <= budget then
            eq(layout.solve(line.items, budget, line.boundary_width).widths, naturals(line))
        end
    end)
end

T['property: gaps fill the budget exactly'] = function()
    H.property(500, function(rng)
        local line, budget = generate(rng)
        local l = layout.solve(line.items, budget, line.boundary_width)
        for _, centering in ipairs { 'window', 'gap' } do
            local p = layout.place(l, budget, centering)
            eq(p.left_gap >= 0 and (p.right_gap or 0) >= 0, true)
            eq(l.total + p.left_gap + (p.right_gap or 0), budget)
            eq(p.right_gap ~= nil, l.has_center)
        end
    end)
end

return T
