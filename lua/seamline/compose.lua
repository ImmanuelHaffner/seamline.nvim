-- The body of `draw` for one line: entries, providers, fitting, layout, transitions and serialisation.

local cache = require 'seamline.cache'
local context = require 'seamline.context'
local errors = require 'seamline.errors'
local hl = require 'seamline.hl'
local layout = require 'seamline.layout'
local render = require 'seamline.render'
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

---Computes and stores an entry's value if it is empty, stale or volatile; async providers do not run yet, so
---their entries show the placeholder.
---@return seamline.Entry? entry nil: the segment failed
local function evaluate(segment, entry, ctx)
    if segment.async then
        return entry
    end
    -- Timed refresh does not exist yet, so a segment with `every` is recomputed on every draw, like a volatile one.
    if entry.has_value and not entry.stale and not segment.volatile and segment.every == nil then
        return entry
    end
    local ok, value = pcall(segment.provider, ctx)
    if not ok then
        fail(segment, value)
        return nil
    end
    local style = segment.hl
    if type(style) == 'function' then
        local ok_hl, result = pcall(style, value, ctx)
        if not ok_hl or (result ~= nil and type(result) ~= 'table') then
            fail(segment, ok_hl and 'hl must return a style table' or result)
            return nil
        end
        style = result
    end
    cache.store(entry, value, style)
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
---@field memoable boolean no segment is volatile or recomputed on every draw, and every key succeeded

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
            if segment.volatile or segment.every ~= nil then
                memoable = false
            end
        end
    end
    return { entries = entries, ctxs = ctxs, memoable = memoable and clean }
end

---Composes the statusline string of `line` for the window `d` describes, from the entries `resolved` found.
---@param line seamline.Line
---@param d seamline.DrawCtx
---@param segments table<string, seamline.Segment>
---@param resolved? seamline.Resolved default: resolved now
---@return string
---@return seamline.Spans
---@return boolean clean every segment succeeded, so the string may be memoised
function M.line(line, d, segments, resolved)
    resolved = resolved or M.resolve(line, d, segments)
    local fill = line.fill
    local fill_color = hl.color(fill, 'bg')
    -- A style without its own colours is drawn in the fill's, or in StatusLine's foreground over a literal fill.
    local default_fg = fill:sub(1, 1) == '#' and 'StatusLine' or fill
    local tl = { transitions = line.transitions, edges = line.edges, fill = fill_color }

    local function finished(style)
        local s = merge(style, {})
        if s.bg == nil then
            s.bg = fill
        end
        if s.fg == nil then
            s.fg = default_fg
        end
        return s
    end

    local halves = transition.halves(#line.center)
    local items = {}
    local n = 0
    for _, group in ipairs(GROUPS) do
        for k, line_entry in ipairs(line[group]) do
            n = n + 1
            local segment = segments[line_entry.name]
            local ctx = resolved.ctxs[n]
            local entry = resolved.entries[n] or nil
            if entry then
                entry = evaluate(segment, entry, ctx)
            end
            local fitter = entry and fitter_of(segment, entry, ctx)
            local natural, minimum = fitter and fitter.natural, fitter and fitter.minimum
            local base, force
            if natural and minimum then
                base, force = styles_of(segment, entry, line_entry, ctx)
            end
            if base then
                local item = {
                    id = #items + 1,
                    name = segment.name,
                    segment = segment,
                    group = group,
                    half = group == 'center' and halves[k] or nil,
                    natural = natural and natural.width,
                    minimum = minimum and minimum.width,
                    shrink = line_entry.shrink,
                    priority = line_entry.priority,
                    fitter = fitter,
                    base = finished(base),
                    force = force,
                    transition = line_entry.overrides.transition or segment.transition,
                    sides = {},
                }
                item.fit = function(width)
                    return rendered_at(item, width).width
                end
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
            local colors = transition.edge_colors(rendered_at(el, w), el.base, fill_color, hl.color, el.force)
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
            return not item.failed
        end, items)
        for i, item in ipairs(items) do
            item.id = i
        end
    end
    local placement = layout.place(result, d.budget, line.centering)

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

    local parts = { '%<' }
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
            local force = item.force
            local function group_of(style)
                local s = force and merge(style, force) or merge(style, {})
                s.nocombine = true
                return hl.group(s)
            end
            parts[#parts + 1] = render.serialize(item.fitter.fit(width), item.base, group_of)
            spans.segments[#spans.segments + 1] = { name = item.name, start = col, width = width }
            col = col + width
        end
    end
    emit_boundary(#seq)

    return table.concat(parts), spans, clean
end

return M
