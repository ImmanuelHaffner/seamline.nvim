-- The body of `draw` for one line: entries, providers, fitting, layout, transitions and serialisation.

local cache = require 'seamline.cache'
local click = require 'seamline.click'
local context = require 'seamline.context'
local errors = require 'seamline.errors'
local hl = require 'seamline.hl'
local layout = require 'seamline.layout'
local render = require 'seamline.render'
local scheduler = require 'seamline.scheduler'
local transition = require 'seamline.transition'

local M = {}

local GROUPS = { 'left', 'center', 'right' }
local FILL, EDGE = layout.FILL, layout.EDGE
local HIDDEN = {
    fit = function()
        return nil
    end,
}
local FIT_FAILED = setmetatable({}, {
    __tostring = function()
        return 'seamline: a fit failed'
    end,
})

---Copies `a` with `b` merged over it; `force` is a flag, not a style field.
local function merge(a, b)
    local s = {}
    for k, v in pairs(a) do
        s[k] = v
    end
    for k, v in pairs(b) do
        if k ~= 'force' then
            s[k] = v
        end
    end
    return s
end

local function source(segment)
    return 'segment ' .. segment.name
end

-- Whether every segment of the line being composed succeeded; a line with a failure is not memoised, so its
-- failing segments are tried again on the next draw.
local clean = true

local function fail(segment, err)
    clean = false
    errors.report(source(segment), err)
end

---Finds a segment's entry for this draw, under its derived key or its scope key, without running anything else.
---@return seamline.Entry? entry nil: the key failed
---@return table|false ctx the scope context the key was derived from, or false when the segment has no key
local function lookup(segment, d)
    if segment.key then
        local ctx = context.scope_ctx(segment.scope, d)
        local ok, key = pcall(segment.key, ctx)
        if not ok or not ((type(key) == 'string' or type(key) == 'number') and key == key) then
            fail(segment, ok and 'key must return a string or a number' or key)
            return nil, ctx
        end
        return cache.get_keyed(segment.name, key), ctx
    end
    return cache.get(segment.name, context.scope_key(segment.scope, d)), false
end

---The scope context of entry `n` of a resolved line, built on first use: most draws evaluate nothing and so need
---none. Passed around as the pair `resolved, n` rather than a closure or a table, which every draw would allocate.
---@param resolved seamline.Resolved
---@param n integer
---@return table
local function ctx_of(resolved, n)
    local ctxs = resolved.ctxs
    local ctx = ctxs[n]
    if not ctx then
        ctx = context.scope_ctx(resolved.segments[n].scope, resolved.d)
        ctxs[n] = ctx
    end
    return ctx
end

---Computes and stores a synchronous entry's value if it is empty, stale or volatile. An async entry is drawn from
---whatever it holds; its runs start outside the draw.
---@return seamline.Entry? entry nil: the segment failed
local function evaluate(segment, entry, resolved, n)
    if segment.async then
        return entry
    end
    if entry.has_value and not entry.stale and not segment.volatile then
        return entry
    end
    local ctx = ctx_of(resolved, n)
    local ok, value = pcall(segment.provider, ctx)
    if not ok then
        fail(segment, value)
        return nil
    end
    local stored, err = scheduler.store(segment, entry, value, ctx)
    if not stored then
        fail(segment, err)
        return nil
    end
    return entry
end

---@return seamline.Fitter? nil: the segment failed
local function fitter_of(segment, entry, resolved, n)
    if entry.fitter then
        return entry.fitter
    end
    local ok, fitter
    if not entry.has_value then
        if segment.placeholder == nil then
            ok, fitter = true, HIDDEN
        else
            -- The placeholder is content as it stands, so the segment's renderer is bypassed.
            local plain = { name = segment.name } ---@diagnostic disable-line: missing-fields
            ok, fitter = pcall(render.fitter, plain, segment.placeholder, ctx_of(resolved, n))
        end
    elseif entry.value == nil or entry.value == false then
        ok, fitter = true, HIDDEN
    else
        ok, fitter = pcall(render.fitter, segment, entry.value, ctx_of(resolved, n))
    end
    if not ok then
        fail(segment, fitter)
        return nil
    end
    entry.fitter = fitter
    return fitter
end

---The content of a laid-out item at `width`. A `fit` that raises marks the item failed and aborts the layout with
---`FIT_FAILED`, so the line is laid out again without it.
---@return seamline.Rendered
local function rendered_at(item, width)
    local ok, rendered = pcall(item.fitter.fit, width)
    if not ok or not rendered then
        fail(item.segment, ok and 'fit returned no content' or rendered)
        item.failed = true
        error(FIT_FAILED, 0)
    end
    return rendered
end

---The `fit` of every layout item: the width of its content at `width`.
local function fit_item(width, item)
    return rendered_at(item, width).width
end

---The base style of an entry in this line, with a line entry's `hl` applied, and the forced style if it forces.
---@return table? base nil: the segment failed
---@return table? force
local function styles_of(segment, entry, line_entry, resolved, n)
    local base = entry.style
    if base == nil and type(segment.hl) == 'table' then
        base = segment.hl
    end
    base = base or {}
    local over = line_entry.overrides.hl
    if type(over) == 'function' then
        local ok, result = pcall(over, entry.value, ctx_of(resolved, n))
        if not ok or (result ~= nil and type(result) ~= 'table') then
            fail(segment, ok and 'a line entry hl must return a style table' or result)
            return nil
        end
        over = result
    end
    if over == nil then
        return base
    end
    if over.force then
        return merge(base, over), over
    end
    return merge({}, over)
end

---The entries a line resolves to in one draw, in line order across its groups.
---@class seamline.Resolved
---@field entries (seamline.Entry|false)[] false: the segment's key failed
---@field ctxs (table|false)[] the scope context of each, once built; false until something needs it
---@field segments seamline.Segment[] the segment of each
---@field d seamline.DrawCtx the draw context the entries were resolved for
---@field memoable boolean no segment but a slot is volatile, and every key succeeded

-- The segments of each line in line order, found once per configuration rather than on every draw.
local line_segments = setmetatable({}, { __mode = 'k' }) ---@type table<seamline.Line, seamline.Segment[]>

local function segments_of(line, segments)
    local list = line_segments[line]
    if not list then
        list = {}
        for _, group in ipairs(GROUPS) do
            for _, line_entry in ipairs(line[group]) do
                list[#list + 1] = segments[line_entry.name]
            end
        end
        line_segments[line] = list
    end
    return list
end

---Resolves each segment of `line` to its entry for the window `d` describes; runs only `key` functions.
---@param line seamline.Line
---@param d seamline.DrawCtx
---@param segments table<string, seamline.Segment>
---@return seamline.Resolved
function M.resolve(line, d, segments)
    clean = true
    local list = segments_of(line, segments)
    local entries, ctxs, memoable = {}, {}, true
    for n, segment in ipairs(list) do
        local entry, ctx = lookup(segment, d)
        entries[n], ctxs[n] = entry or false, ctx
        -- A volatile slot is re-rendered into the memoised string on every draw.
        if segment.volatile and not segment.width then
            memoable = false
        end
    end
    return { entries = entries, ctxs = ctxs, segments = list, d = d, memoable = memoable and clean }
end

---What every segment of a line is drawn against: the fill, and the colours a style without its own takes.
local function params_of(line)
    local fill = line.fill
    return {
        fill = fill,
        fill_color = hl.color(fill, 'bg'),
        -- A style without a foreground takes the fill's, or StatusLine's over a literal fill.
        default_fg = fill:sub(1, 1) == '#' and 'StatusLine' or fill,
    }
end

local function finished(p, style)
    local s = merge(style, {})
    if s.bg == nil then
        s.bg = p.fill
    end
    if s.fg == nil then
        s.fg = p.default_fg
    end
    return s
end

---What one line entry draws of one cache entry, kept across draws as its layout item: its styles, and at each width
---its edge colours and its statusline text. It holds while the entry keeps its fitter, which every store replaces,
---and while the group pool keeps its epoch, which a colour-scheme change or a collection advances. Reusing it spares
---every draw the allocations, which the garbage collector would otherwise charge to the draw path.
---@class seamline.View: seamline.LayoutItem
---@field name string
---@field segment seamline.Segment
---@field fitter seamline.Fitter
---@field epoch integer
---@field base table
---@field force? table
---@field transition? seamline.Cell[]
---@field clicks? seamline.ClickMarkers
---@field sides table<integer, seamline.Side>
---@field strs table<integer, string>
---@field half? integer
---@field slot? seamline.SlotState set by the draw that uses the item
---@field failed? boolean set by the draw whose fit failed

---Evaluates, fits and styles one line entry, and returns its layout item; nil when the segment is hidden or failed.
---@return seamline.View?
local function make_item(p, segment, line_entry, entry, resolved, n)
    if entry then
        entry = evaluate(segment, entry, resolved, n)
    end
    local fitter = entry and fitter_of(segment, entry, resolved, n)
    if not (fitter and fitter.natural and fitter.minimum) then
        return nil
    end
    ---@cast entry seamline.Entry
    local views = entry.views
    local view = views and views[line_entry]
    local epoch = hl.epoch()
    if view and view.fitter == fitter and view.epoch == epoch then
        view.failed, view.slot = nil, nil
        return view
    end
    local base, force = styles_of(segment, entry, line_entry, resolved, n)
    if not base then
        return nil
    end
    view = {
        name = segment.name,
        segment = segment,
        natural = fitter.natural.width,
        minimum = fitter.minimum.width,
        fit = fit_item,
        shrink = line_entry.shrink,
        priority = line_entry.priority,
        fitter = fitter,
        epoch = epoch,
        base = finished(p, base),
        force = force,
        transition = line_entry.overrides.transition or segment.transition,
        clicks = click.markers_of(segment, line_entry),
        sides = {},
        strs = {},
    }
    if not views then
        views = {}
        entry.views = views
    end
    views[line_entry] = view
    return view
end

---The colours an item visibly shows at its edges when drawn at `width`.
local function colors_at(p, item, width)
    return transition.edge_colors(rendered_at(item, width), item.base, p.fill_color, hl.color, item.force)
end

---The statusline text of an item at `width`.
local function serialize(item, width)
    local str = item.strs[width]
    if str then
        return str
    end
    local force = item.force
    local function group_of(style)
        local s = force and merge(style, force) or merge(style, {})
        s.nocombine = true
        return hl.group(s)
    end
    local slot = item.segment.width and item.segment or nil
    str = render.serialize(item.fitter.fit(width), item.base, group_of, slot, item.clicks)
    item.strs[width] = str
    return str
end

---What a line draws with until the group pool's epoch changes: what its segments are drawn against, its fill's
---text, and its boundaries by the pair of sides they separate, each `{ width, owner, inks, str }` once resolved.
---Sides are kept by their views, so a boundary is found again as long as both views hold.
---@class seamline.LineState
---@field epoch integer
---@field p { fill: string, fill_color?: string, default_fg: string }
---@field tl seamline.TransitionLine
---@field known table
---@field fill_text string

local states = setmetatable({}, { __mode = 'k' }) ---@type table<seamline.Line, seamline.LineState>
local LINE_STATE ---@type metatable set below, where layout's use of it is explained

---The state of `line` for the current epoch of the group pool.
---@return seamline.LineState
local function line_state(line)
    local st = states[line]
    local epoch = hl.epoch()
    if not st or st.epoch ~= epoch then
        local p = params_of(line)
        st = setmetatable({
            epoch = epoch,
            p = p,
            tl = {
                transitions = line.transitions,
                terminators = line.terminators,
                edges = line.edges,
                fill = p.fill_color,
            },
            known = setmetatable({}, { __mode = 'k' }),
            fill_text = '%#' .. hl.group { bg = p.fill, fg = p.default_fg, nocombine = true } .. '#',
        }, LINE_STATE)
        states[line] = st
    end
    return st
end

---The boundary between sides `a` and `b` of a line, with its width; its text is built when first asked for.
local function boundary_between(cache_pairs, a, b, tl)
    local by_b = cache_pairs[a]
    if not by_b then
        by_b = setmetatable({}, { __mode = 'k' })
        cache_pairs[a] = by_b
    end
    local bd = by_b[b]
    if not bd then
        bd = { width = transition.width(a, b, tl) }
        by_b[b] = bd
    end
    return bd
end

---Fills in the owner, inks and text of a boundary found by `boundary_between`.
local function boundary_text(bd, a, b, tl)
    if bd.str then
        return bd
    end
    local resolved = transition.boundary(a, b, tl)
    local parts, inks = {}, {}
    for i, cell in ipairs(resolved.cells) do
        local group = hl.group { fg = cell.fg, bg = cell.bg, nocombine = true }
        parts[i] = '%#' .. group .. '#' .. (cell.glyph:gsub('%%', '%%%%'))
        inks[i] = cell.ink
    end
    bd.owner, bd.inks, bd.str = resolved.owner, inks, table.concat(parts)
    return bd
end

---The line entry at index `n` of a line, counting across its groups in order, and its group.
local function entry_at(line, n)
    for _, group in ipairs(GROUPS) do
        local list = line[group]
        if n <= #list then
            return list[n], group
        end
        n = n - #list
    end
end

---What a slot of a drawn line shows, which decides whether it can be re-rendered alone.
---@class seamline.SlotState
---@field index integer the slot's index among the line's entries, as in `seamline.Resolved`
---@field visible boolean its value and content show something, whether or not layout kept it
---@field volatile boolean its provider runs on every draw, so it is re-rendered on every draw
---@field colors? { bg_left: string, bg_right: string, fg_left?: string, fg_right?: string }
---@field piece? integer its piece of the drawn string, when layout kept it

---The statusline string of a drawn line as the parts it was joined from, so each slot that layout kept can be
---replaced by the index of its part.
---@class seamline.Pieces
---@field pieces string[] concatenated, the statusline string
---@field slots seamline.SlotState[] every slot of the line, in line order

---Re-renders the slot at index `n` of `line` from its entry as `resolved` found it, exactly as a full draw would.
---@param line seamline.Line
---@param segments table<string, seamline.Segment>
---@param resolved seamline.Resolved
---@param n integer
---@return { visible: boolean, colors?: table, str?: string }? nil: the segment failed
function M.slot(line, segments, resolved, n)
    clean = true
    local p = line_state(line).p
    local line_entry = entry_at(line, n)
    local segment = segments[line_entry.name]
    local item = make_item(p, segment, line_entry, resolved.entries[n] or nil, resolved, n)
    if not clean then
        return nil
    end
    if not item then
        return { visible = false }
    end
    local ok, colors = pcall(colors_at, p, item, segment.width)
    if not ok then
        return nil
    end
    return { visible = true, colors = colors, str = serialize(item, segment.width) }
end

-- Sides are interned by what decides a boundary, so a segment whose value changed but whose edges look the same
-- meets its neighbours through boundaries already resolved. Bounded: cleared past the limit, which only costs
-- boundaries resolved again.
local SIDES_LIMIT = 4096
local sides_trie, sides_count = {}, 0
local NO = {}

local function intern(group, half, tr, bg_left, bg_right, fg_left, fg_right)
    local node = sides_trie
    for _, k in ipairs { group, half or NO, tr or NO, bg_left or NO, bg_right or NO, fg_left or NO } do
        local next = node[k]
        if not next then
            next = {}
            node[k] = next
        end
        node = next
    end
    local key = fg_right or NO
    local s = node[key]
    if not s then
        if sides_count >= SIDES_LIMIT then
            sides_trie, sides_count = {}, 0
            return intern(group, half, tr, bg_left, bg_right, fg_left, fg_right)
        end
        s = {
            group = group,
            half = half,
            bg_left = bg_left,
            bg_right = bg_right,
            fg_left = fg_left,
            fg_right = fg_right,
            transition = tr,
        }
        node[key] = s
        sides_count = sides_count + 1
    end
    return s
end

---The side an element of the visible sequence shows its neighbours at width `w`: an item's group, place and edge
---colours, kept by its view; `FILL` and `EDGE` stand for themselves.
local function side_of(p, el, w)
    if el == FILL or el == EDGE then
        return el
    end
    local s = el.sides[w]
    if not s then
        local c = colors_at(p, el, w)
        s = intern(el.group, el.half, el.transition, c.bg_left, c.bg_right, c.fg_left, c.fg_right)
        el.sides[w] = s
    end
    return s
end

-- What layout calls as `boundary_width` is the line's state itself, callable: a closure made per draw would keep
-- LuaJIT from compiling the draw path.
LINE_STATE = {
    __call = function(st, a, b, wa, wb)
        return boundary_between(st.known, side_of(st.p, a, wa), side_of(st.p, b, wb), st.tl).width
    end,
}

---Lays `items` out in `budget`; a fit that raises hides its segment, and the line is laid out again without it.
local function solve(st, items, budget)
    while true do
        local ok, res = pcall(layout.solve, items, budget, st)
        if ok then
            return items, res
        end
        if res ~= FIT_FAILED then
            error(res, 0)
        end
        local kept = {}
        for _, item in ipairs(items) do
            if item.failed then
                if item.slot then
                    item.slot.visible = false
                end
            else
                kept[#kept + 1] = item
                item.id = #kept
            end
        end
        items = kept
    end
end

---The text of one line being serialised, as parts, with the spans of what it has drawn so far.
---@class seamline.Output
---@field parts string[]
---@field col integer
---@field spans seamline.Spans

-- Runs of spaces for the gaps, built once rather than on every draw.
local SPACES = setmetatable({}, {
    __index = function(t, w)
        if w > 1024 then
            return nil
        end
        local s = (' '):rep(w)
        rawset(t, w, s)
        return s
    end,
})

---Emits the boundary after position `k` of the visible sequence `seq`, whose elements' indices among the segments
---are `index_of`.
local function emit_boundary(st, out, seq, index_of, k)
    local a = k == 0 and EDGE or seq[k]
    local b = k == #seq and EDGE or seq[k + 1]
    local bd = boundary_text(boundary_between(st.known, a, b, st.tl), a, b, st.tl)
    if bd.width == 0 then
        return
    end
    out.parts[#out.parts + 1] = bd.str
    local transitions = out.spans.transitions
    transitions[#transitions + 1] = {
        start = out.col,
        owner = bd.owner,
        left = index_of[k],
        right = index_of[k + 1],
        inks = bd.inks,
    }
    out.col = out.col + bd.width
end

---Composes the statusline string of `line` for the window `d` describes, from the entries `resolved` found.
---@param line seamline.Line
---@param d seamline.DrawCtx
---@param segments table<string, seamline.Segment>
---@param resolved? seamline.Resolved default: resolved now
---@return string
---@return seamline.Spans
---@return boolean clean every segment succeeded, so the string may be memoised
---@return seamline.Pieces
function M.line(line, d, segments, resolved)
    resolved = resolved or M.resolve(line, d, segments)
    local st = line_state(line)
    local p = st.p

    local halves = transition.halves(#line.center)
    local items = {}
    local slots = {} ---@type seamline.SlotState[]
    local n = 0
    for _, group in ipairs(GROUPS) do
        for k, line_entry in ipairs(line[group]) do
            n = n + 1
            local segment = segments[line_entry.name]
            local item = make_item(p, segment, line_entry, resolved.entries[n] or nil, resolved, n)
            if segment.width then
                slots[#slots + 1] = { index = n, visible = item ~= nil, volatile = segment.volatile }
                if item then
                    item.slot = slots[#slots]
                end
            end
            if item then
                item.id = #items + 1
                item.group = group
                item.half = group == 'center' and halves[k] or nil
                items[#items + 1] = item
            end
        end
    end

    local result
    items, result = solve(st, items, d.budget)
    local placement = layout.place(result, d.budget, line.centering)

    -- A slot's colours are those at its one width; they decide its transitions wherever layout puts it.
    for _, item in ipairs(items) do
        if item.slot then
            item.slot.colors = colors_at(p, item, item.segment.width)
        end
    end

    -- The visible sequence, with the item behind each of its elements; equal sides are one object, so the items
    -- cannot be found from the sides.
    local seq, seq_items, index_of, count = {}, {}, {}, 0
    for g = 1, 3 do
        local group = GROUPS[g]
        local any = false
        for _, item in ipairs(items) do
            local w = result.widths[item.id]
            if w and item.group == group then
                seq[#seq + 1] = side_of(p, item, w)
                count = count + 1
                seq_items[#seq], index_of[#seq] = item, count
                any = true
            end
        end
        -- The gaps: one after the left group, and one after the centre when it shows anything.
        if g == 1 or (g == 2 and any) then
            seq[#seq + 1] = FILL
        end
    end

    -- Every segment, boundary and gap is a part of its own, so a slot's text can be replaced by its index.
    local out = {
        parts = { '%<' },
        col = 0,
        spans = { fill = p.fill_color, budget = d.budget, total = result.total, segments = {}, transitions = {} },
    }
    local fill_text = st.fill_text
    local gaps, gap = { placement.left_gap, placement.right_gap }, 0
    local spans_segments = out.spans.segments
    local parts = out.parts
    for k, el in ipairs(seq) do
        emit_boundary(st, out, seq, index_of, k - 1)
        if el == FILL then
            gap = gap + 1
            local w = gaps[gap] or 0
            parts[#parts + 1] = fill_text
            parts[#parts + 1] = SPACES[w] or (' '):rep(w)
            out.col = out.col + w
        else
            local item = seq_items[k]
            local width = result.widths[item.id]
            parts[#parts + 1] = serialize(item, width)
            if item.slot then
                item.slot.piece = #parts
            end
            spans_segments[#spans_segments + 1] = { name = item.name, start = out.col, width = width }
            out.col = out.col + width
        end
    end
    emit_boundary(st, out, seq, index_of, #seq)

    return table.concat(parts), out.spans, clean, { pieces = parts, slots = slots }
end

return M
