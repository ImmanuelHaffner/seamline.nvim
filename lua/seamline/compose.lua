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
---@return table ctx
local function lookup(segment, d)
    local ctx = context.scope_ctx(segment.scope, d)
    if segment.key then
        local ok, key = pcall(segment.key, ctx)
        if not ok or not ((type(key) == 'string' or type(key) == 'number') and key == key) then
            fail(segment, ok and 'key must return a string or a number' or key)
            return nil, ctx
        end
        return cache.get_keyed(segment.name, key), ctx
    end
    return cache.get(segment.name, context.scope_key(segment.scope, d)), ctx
end

---Computes and stores a synchronous entry's value if it is empty, stale or volatile. An async entry is drawn from
---whatever it holds; its runs start outside the draw.
---@return seamline.Entry? entry nil: the segment failed
local function evaluate(segment, entry, ctx)
    if segment.async then
        return entry
    end
    if entry.has_value and not entry.stale and not segment.volatile then
        return entry
    end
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
local function fitter_of(segment, entry, ctx)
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
            ok, fitter = pcall(render.fitter, plain, segment.placeholder, ctx)
        end
    elseif entry.value == nil or entry.value == false then
        ok, fitter = true, HIDDEN
    else
        ok, fitter = pcall(render.fitter, segment, entry.value, ctx)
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

---The base style of an entry in this line, with a line entry's `hl` applied, and the forced style if it forces.
---@return table? base nil: the segment failed
---@return table? force
local function styles_of(segment, entry, line_entry, ctx)
    local base = entry.style
    if base == nil and type(segment.hl) == 'table' then
        base = segment.hl
    end
    base = base or {}
    local over = line_entry.overrides.hl
    if type(over) == 'function' then
        local ok, result = pcall(over, entry.value, ctx)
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
---@field ctxs table[] the scope context of each
---@field memoable boolean no segment but a slot is volatile, and every key succeeded

---Resolves each segment of `line` to its entry for the window `d` describes; runs only `key` functions.
---@param line seamline.Line
---@param d seamline.DrawCtx
---@param segments table<string, seamline.Segment>
---@return seamline.Resolved
function M.resolve(line, d, segments)
    clean = true
    local entries, ctxs, memoable, n = {}, {}, true, 0
    for _, group in ipairs(GROUPS) do
        for _, line_entry in ipairs(line[group]) do
            n = n + 1
            local segment = segments[line_entry.name]
            local entry, ctx = lookup(segment, d)
            entries[n], ctxs[n] = entry or false, ctx
            -- A volatile slot is re-rendered into the memoised string on every draw.
            if segment.volatile and not segment.width then
                memoable = false
            end
        end
    end
    return { entries = entries, ctxs = ctxs, memoable = memoable and clean }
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

---Evaluates, fits and styles one line entry; nil when the segment is hidden or failed.
local function make_item(p, segment, line_entry, entry, ctx)
    if entry then
        entry = evaluate(segment, entry, ctx)
    end
    local fitter = entry and fitter_of(segment, entry, ctx)
    if not (fitter and fitter.natural and fitter.minimum) then
        return nil
    end
    local base, force = styles_of(segment, entry, line_entry, ctx)
    if not base then
        return nil
    end
    local item = {
        name = segment.name,
        segment = segment,
        natural = fitter.natural.width,
        minimum = fitter.minimum.width,
        shrink = line_entry.shrink,
        priority = line_entry.priority,
        fitter = fitter,
        base = finished(p, base),
        force = force,
        transition = line_entry.overrides.transition or segment.transition,
        clicks = click.markers_of(segment, line_entry),
        sides = {},
    }
    item.fit = function(width)
        return rendered_at(item, width).width
    end
    return item
end

---The colours an item visibly shows at its edges when drawn at `width`.
local function colors_at(p, item, width)
    return transition.edge_colors(rendered_at(item, width), item.base, p.fill_color, hl.color, item.force)
end

---The statusline text of an item at `width`.
local function serialize(item, width)
    local force = item.force
    local function group_of(style)
        local s = force and merge(style, force) or merge(style, {})
        s.nocombine = true
        return hl.group(s)
    end
    local slot = item.segment.width and item.segment or nil
    return render.serialize(item.fitter.fit(width), item.base, group_of, slot, item.clicks)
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

---The statusline string of a drawn line, split so each slot that layout kept is a piece of its own.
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
    local p = params_of(line)
    local line_entry = entry_at(line, n)
    local segment = segments[line_entry.name]
    local item = make_item(p, segment, line_entry, resolved.entries[n] or nil, resolved.ctxs[n])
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
    local p = params_of(line)
    local fill, fill_color, default_fg = p.fill, p.fill_color, p.default_fg
    local tl = { transitions = line.transitions, edges = line.edges, fill = fill_color }

    local halves = transition.halves(#line.center)
    local items = {}
    local slots = {} ---@type seamline.SlotState[]
    local n = 0
    for _, group in ipairs(GROUPS) do
        for k, line_entry in ipairs(line[group]) do
            n = n + 1
            local segment = segments[line_entry.name]
            local item = make_item(p, segment, line_entry, resolved.entries[n] or nil, resolved.ctxs[n])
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

    local function side(el, w)
        if el == FILL or el == EDGE then
            return el
        end
        local s = el.sides[w]
        if not s then
            local colors = colors_at(p, el, w)
            s = {
                group = el.group,
                half = el.half,
                bg_left = colors.bg_left,
                bg_right = colors.bg_right,
                fg_left = colors.fg_left,
                fg_right = colors.fg_right,
                transition = el.transition,
            }
            el.sides[w] = s
        end
        return s
    end
    local function boundary_width(a, b, wa, wb)
        return transition.width(side(a, wa), side(b, wb), tl)
    end

    -- A fit that raises hides its segment: lay out again without it.
    local result
    while true do
        local ok, res = pcall(layout.solve, items, d.budget, boundary_width)
        if ok then
            result = res
            break
        end
        if res ~= FIT_FAILED then
            error(res, 0)
        end
        items = vim.tbl_filter(function(item)
            if item.failed and item.slot then
                item.slot.visible = false
            end
            return not item.failed
        end, items)
        for i, item in ipairs(items) do
            item.id = i
        end
    end
    local placement = layout.place(result, d.budget, line.centering)

    -- A slot's colours are those at its one width; they decide its transitions wherever layout puts it.
    for _, item in ipairs(items) do
        if item.slot then
            item.slot.colors = colors_at(p, item, item.segment.width)
        end
    end

    local visible = { left = {}, center = {}, right = {} }
    local by_side = {}
    for _, item in ipairs(items) do
        local w = result.widths[item.id]
        if w then
            local s = side(item, w)
            table.insert(visible[item.group], s)
            by_side[s] = item
        end
    end
    local seq = transition.sequence(visible.left, visible.center, visible.right)
    local boundaries = transition.resolve(seq, tl)

    -- Text between slots accumulates in `parts`; each slot layout kept becomes a piece of its own.
    local pieces, parts = {}, { '%<' }
    local function flush()
        pieces[#pieces + 1] = table.concat(parts)
        parts = {}
    end
    local col = 0
    local spans = { fill = fill_color, budget = d.budget, total = result.total, segments = {}, transitions = {} }
    local index_of, count = {}, 0
    for k, el in ipairs(seq) do
        if el ~= FILL then
            count = count + 1
            index_of[k] = count
        end
    end

    local function emit_boundary(k)
        local cells = boundaries[k + 1].cells
        if #cells == 0 then
            return
        end
        local inks = {}
        for i, cell in ipairs(cells) do
            local group = hl.group { fg = cell.fg, bg = cell.bg, nocombine = true }
            parts[#parts + 1] = '%#' .. group .. '#' .. (cell.glyph:gsub('%%', '%%%%'))
            inks[i] = cell.ink
        end
        spans.transitions[#spans.transitions + 1] = {
            start = col,
            owner = boundaries[k + 1].owner,
            left = index_of[k],
            right = index_of[k + 1],
            inks = inks,
        }
        col = col + #cells
    end

    local fill_group = hl.group { bg = fill, fg = default_fg, nocombine = true }
    local gaps, gap = { placement.left_gap, placement.right_gap }, 0
    for k, el in ipairs(seq) do
        emit_boundary(k - 1)
        if el == FILL then
            gap = gap + 1
            local w = gaps[gap] or 0
            parts[#parts + 1] = '%#' .. fill_group .. '#' .. (' '):rep(w)
            col = col + w
        else
            local item = by_side[el]
            local width = result.widths[item.id]
            local str = serialize(item, width)
            if item.slot then
                flush()
                pieces[#pieces + 1] = str
                item.slot.piece = #pieces
            else
                parts[#parts + 1] = str
            end
            spans.segments[#spans.segments + 1] = { name = item.name, start = col, width = width }
            col = col + width
        end
    end
    emit_boundary(#seq)
    flush()

    return table.concat(pieces), spans, clean, { pieces = pieces, slots = slots }
end

return M
