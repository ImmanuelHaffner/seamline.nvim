-- Chooses every segment's width, or hides it, so the line fits its budget, and places the groups in it.
-- Pure: it reads only its arguments.

local M = {}

---Stands for a gap between groups in the visible sequence; it is drawn in the line's fill.
M.FILL = setmetatable({}, {
    __tostring = function()
        return 'seamline.layout.FILL'
    end,
})

---Stands for an outer edge of the line.
M.EDGE = setmetatable({}, {
    __tostring = function()
        return 'seamline.layout.EDGE'
    end,
})

---@class seamline.LayoutItem
---@field id any key of the item's width in the result
---@field group 'left'|'center'|'right'
---@field natural integer
---@field minimum integer
---@field fit fun(width: integer, item: seamline.LayoutItem): integer width of the widest content no wider than
---`width`; monotone. Called with the item itself, so one function can serve every item.
---@field shrink integer
---@field priority integer

---@class seamline.Layout
---@field widths table<any, integer|false> by item id; `false`: hidden
---@field total integer cells of segments and boundaries, gaps excluded
---@field left integer cells of the left side: its segments, their boundaries, the left edge
---@field center integer cells of the centre, including its boundaries with the gaps
---@field right integer cells of the right side, as for the left
---@field has_center boolean whether a centre segment is visible, which gives the line two gaps

---Cells of the boundary between two neighbours, each an item, `M.FILL` or `M.EDGE`, at the widths `wa` and `wb`
---chosen for them so far (`nil` for `FILL` and `EDGE`). The width may depend on them, because a segment's
---content at another width may show another colour at its edge.
---@alias seamline.BoundaryWidth fun(a: table, b: table, wa?: integer, wb?: integer): integer

local LEFT, CENTER, RIGHT = 1, 2, 3
local SIDE = { left = LEFT, center = CENTER, right = RIGHT }

---Adds element `el` after `prev` in the visible sequence: its width to its side, the boundary to the side that
---owns it. A boundary touching the left side belongs to it, one touching the right side to that, any other to
---the centre.
local function add(sums, boundary_width, prev, prev_w, prev_side, el, w, side)
    local owner = (prev_side == LEFT or side == LEFT) and LEFT
        or (prev_side == RIGHT or side == RIGHT) and RIGHT
        or CENTER
    sums[owner] = sums[owner] + boundary_width(prev, el, prev_w, w)
    sums[side] = sums[side] + (w or 0)
end

---Adds the visible items of `group` to the sums, after `prev`; returns the last one and its width and side.
local function visit(items, widths, boundary_width, sums, group, side, prev, prev_w, prev_side)
    for i = 1, #items do
        local item = items[i]
        if widths[i] and item.group == group then
            add(sums, boundary_width, prev, prev_w, prev_side, item, widths[i], side)
            prev, prev_w, prev_side = item, widths[i], side
        end
    end
    return prev, prev_w, prev_side
end

---Measures the visible sequence: EDGE, left items, FILL, [centre items, FILL], right items, EDGE.
---@return integer total
---@return integer[] sums cells by side
---@return boolean has_center
local function measure(items, widths, boundary_width)
    local n, has_center = #items, false
    for i = 1, n do
        if widths[i] and items[i].group == 'center' then
            has_center = true
            break
        end
    end
    local sums = { 0, 0, 0 }
    local prev, prev_w, prev_side = visit(items, widths, boundary_width, sums, 'left', LEFT, M.EDGE, nil, LEFT)
    add(sums, boundary_width, prev, prev_w, prev_side, M.FILL, nil, CENTER)
    prev, prev_w, prev_side = M.FILL, nil, CENTER
    if has_center then
        prev, prev_w, prev_side = visit(items, widths, boundary_width, sums, 'center', CENTER, prev, prev_w, prev_side)
        add(sums, boundary_width, prev, prev_w, prev_side, M.FILL, nil, CENTER)
        prev, prev_w, prev_side = M.FILL, nil, CENTER
    end
    prev, prev_w, prev_side = visit(items, widths, boundary_width, sums, 'right', RIGHT, prev, prev_w, prev_side)
    add(sums, boundary_width, prev, prev_w, prev_side, M.EDGE, nil, RIGHT)
    return sums[1] + sums[2] + sums[3], sums, has_center
end

---The visible neighbours of item `i` within its group, or the gap or edge beyond them, with their widths.
local function neighbours(items, widths, i)
    local group = items[i].group
    local prev, prev_w = group == 'left' and M.EDGE or M.FILL, nil
    for k = i - 1, 1, -1 do
        if widths[k] and items[k].group == group then
            prev, prev_w = items[k], widths[k]
            break
        end
    end
    local next, next_w = group == 'right' and M.EDGE or M.FILL, nil
    for k = i + 1, #items do
        if widths[k] and items[k].group == group then
            next, next_w = items[k], widths[k]
            break
        end
    end
    return prev, prev_w, next, next_w
end

---The change of the total when visible item `i` changes width to `w`: its own width and the two boundaries beside
---it, re-counted at the new width.
local function delta(items, widths, boundary_width, i, w)
    local item, old = items[i], widths[i]
    local prev, prev_w, next, next_w = neighbours(items, widths, i)
    return w
        - old
        + boundary_width(prev, item, prev_w, w)
        - boundary_width(prev, item, prev_w, old)
        + boundary_width(item, next, w, next_w)
        - boundary_width(item, next, old, next_w)
end

---Whether item `i` is the only visible one of the centre, whose appearance or disappearance changes the sequence
---beyond its neighbours: the centre brings a second gap.
local function alone_in_center(items, widths, i)
    if items[i].group ~= 'center' then
        return false
    end
    for k = 1, #items do
        if k ~= i and widths[k] and items[k].group == 'center' then
            return false
        end
    end
    return true
end

---The total after visible item `i` is hidden, given the total `total` before; `widths` is left unchanged.
local function after_hiding(items, widths, boundary_width, i, total)
    if alone_in_center(items, widths, i) then
        local w = widths[i]
        widths[i] = false
        local t = measure(items, widths, boundary_width)
        widths[i] = w
        return t
    end
    local item, w = items[i], widths[i]
    local prev, prev_w, next, next_w = neighbours(items, widths, i)
    return total
        - w
        - boundary_width(prev, item, prev_w, w)
        - boundary_width(item, next, w, next_w)
        + boundary_width(prev, next, prev_w, next_w)
end

---Distance of each item from its group's anchor, 1 being nearest: the left edge for `left`, the right edge for
---`right`, the middle for `center`.
local function distances(items)
    local count, seen, d = { 0, 0, 0 }, { 0, 0, 0 }, {}
    for _, item in ipairs(items) do
        local g = SIDE[item.group]
        count[g] = count[g] + 1
    end
    for i, item in ipairs(items) do
        local g = SIDE[item.group]
        seen[g] = seen[g] + 1
        local k, n = seen[g], count[g]
        if g == LEFT then
            d[i] = k
        elseif g == RIGHT then
            d[i] = n - k + 1
        else
            d[i] = math.floor(math.abs(2 * k - n - 1) / 2) + 1
        end
    end
    return d
end

---Splits `amount` cells in proportion to integer `weights` by largest remainder: each share is the floor of its
---exact value, and the cells left over go one each to the largest remainders, ties to the earlier weight, so the
---shares sum to `amount` exactly. Requires `amount` to be at most the sum of the weights.
---@param amount integer
---@param weights integer[]
---@return integer[]
function M.shares(amount, weights)
    local sum = 0
    for _, w in ipairs(weights) do
        sum = sum + w
    end
    local shares, rest, order, given = {}, {}, {}, 0
    for i, w in ipairs(weights) do
        local exact = amount * w
        shares[i] = sum > 0 and math.floor(exact / sum) or 0
        rest[i] = sum > 0 and exact % sum or 0
        given = given + shares[i]
        -- Insertion by descending remainder; equal remainders keep their order, so ties go to the earlier weight.
        local j = i - 1
        while j > 0 and rest[order[j]] < rest[i] do
            order[j + 1] = order[j]
            j = j - 1
        end
        order[j + 1] = i
    end
    for k = 1, amount - given do
        local i = order[k]
        shares[i] = shares[i] + 1
    end
    return shares
end

local function result(items, widths, boundary_width)
    local total, sums, has_center = measure(items, widths, boundary_width)
    local by_id = {}
    for i, item in ipairs(items) do
        by_id[item.id] = widths[i]
    end
    return { widths = by_id, total = total, left = sums[1], center = sums[2], right = sums[3], has_center = has_center }
end

---Item indices ordered nearest their group's anchor first, ties to the earlier item. An insertion sort: lines are
---short, and it needs no comparison closure, which would keep LuaJIT from compiling the draw path.
local function by_nearest(d, n)
    local order = {}
    for i = 1, n do
        local j = i - 1
        while j > 0 and d[order[j]] > d[i] do
            order[j + 1] = order[j]
            j = j - 1
        end
        order[j + 1] = i
    end
    return order
end

---Grows visible item `i` to `w` unless the boundaries beside it, re-counted, would overflow the budget. `s` holds
---the solve's state: `items`, `widths`, `boundary_width`, `budget` and the running `total`.
local function grow(s, i, w)
    if w > s.widths[i] then
        local change = delta(s.items, s.widths, s.boundary_width, i, w)
        if s.total + change <= s.budget then
            s.total = s.total + change
            s.widths[i] = w
        end
    end
end

---Chooses each item's width or hides it so the line fits `budget`: shed by ascending level until it fits, then
---refill the levels that were shed, in descending order.
---@param items seamline.LayoutItem[] in line order
---@param budget integer
---@param boundary_width seamline.BoundaryWidth
---@return seamline.Layout
function M.solve(items, budget, boundary_width)
    local n = #items
    local widths = {}
    for i = 1, n do
        widths[i] = items[i].natural
    end
    local total = measure(items, widths, boundary_width)
    if total <= budget then
        return result(items, widths, boundary_width)
    end

    local nearest = by_nearest(distances(items), n)

    local level_set, levels = {}, {}
    for _, item in ipairs(items) do
        local shrink, priority = item.shrink, item.priority
        if not level_set[shrink] then
            level_set[shrink] = true
            levels[#levels + 1] = shrink
        end
        if not level_set[priority] then
            level_set[priority] = true
            levels[#levels + 1] = priority
        end
    end
    table.sort(levels)

    -- Shed.
    local shed = {}
    for _, level in ipairs(levels) do
        if total <= budget then
            break
        end
        shed[#shed + 1] = level

        local shrinkable, slack, combined = {}, {}, 0
        for i = 1, n do
            local w, item = widths[i], items[i]
            if w and item.shrink == level and w > item.minimum then
                shrinkable[#shrinkable + 1] = i
                slack[#slack + 1] = w - item.minimum
                combined = combined + w - item.minimum
            end
        end
        if combined > 0 then
            local share = M.shares(math.min(total - budget, combined), slack)
            for k, i in ipairs(shrinkable) do
                if share[k] > 0 then
                    local item = items[i]
                    local w = item.fit(widths[i] - share[k], item)
                    if w < widths[i] then
                        total = total + delta(items, widths, boundary_width, i, w)
                        widths[i] = w
                    end
                end
            end
        end

        for k = n, 1, -1 do
            if total <= budget then
                break
            end
            local i = nearest[k]
            if widths[i] and items[i].priority == level then
                total = after_hiding(items, widths, boundary_width, i, total)
                widths[i] = false
            end
        end
    end

    -- Refill.
    local s = { items = items, widths = widths, boundary_width = boundary_width, budget = budget, total = total }
    for k = #shed, 1, -1 do
        local level = shed[k]

        local shrunk, lost, lost_sum = {}, {}, 0
        for _, i in ipairs(nearest) do
            local w, item = widths[i], items[i]
            if w and item.shrink == level and w < item.natural then
                shrunk[#shrunk + 1] = i
                lost[#lost + 1] = item.natural - w
                lost_sum = lost_sum + item.natural - w
            end
        end
        if lost_sum > 0 and s.total < budget then
            local share = M.shares(math.min(budget - s.total, lost_sum), lost)
            for j, i in ipairs(shrunk) do
                if share[j] > 0 then
                    grow(s, i, items[i].fit(widths[i] + share[j], items[i]))
                end
            end
            -- What a coarse segment could not use goes to the others, nearest the anchor first.
            for _, i in ipairs(shrunk) do
                if s.total >= budget then
                    break
                end
                grow(s, i, items[i].fit(widths[i] + budget - s.total, items[i]))
            end
        end

        for _, i in ipairs(nearest) do
            local item = items[i]
            if widths[i] == false and item.priority == level then
                widths[i] = item.minimum
                -- Showing is hiding undone: the total it is undone from is the one with the item at its minimum.
                local with = s.total
                if alone_in_center(items, widths, i) then
                    with = measure(items, widths, boundary_width)
                else
                    local prev, prev_w, next, next_w = neighbours(items, widths, i)
                    with = s.total
                        + item.minimum
                        + boundary_width(prev, item, prev_w, item.minimum)
                        + boundary_width(item, next, item.minimum, next_w)
                        - boundary_width(prev, next, prev_w, next_w)
                end
                if with <= budget then
                    s.total = with
                    grow(s, i, item.fit(item.minimum + budget - with, item))
                else
                    widths[i] = false
                end
            end
        end
    end

    return result(items, widths, boundary_width)
end

---Places the groups in the budget: `center` on the window's axis, or in the gap between the sides when a side
---reaches past its half of the line or `centering` is `'gap'`. `right_gap` is `nil` when no centre segment is
---visible, since the line then has a single gap.
---@param layout seamline.Layout
---@param budget integer
---@param centering 'window'|'gap'
---@return { left_gap: integer, right_gap?: integer }
function M.place(layout, budget, centering)
    local gap = math.max(0, budget - layout.total)
    if not layout.has_center then
        return { left_gap = gap }
    end
    if centering == 'window' then
        local start = math.floor((budget - layout.center) / 2)
        local left_gap = start - layout.left
        local right_gap = budget - start - layout.center - layout.right
        if left_gap >= 0 and right_gap >= 0 then
            return { left_gap = left_gap, right_gap = right_gap }
        end
    end
    local left_gap = math.floor(gap / 2)
    return { left_gap = left_gap, right_gap = gap - left_gap }
end

return M
