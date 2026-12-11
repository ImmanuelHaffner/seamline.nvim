-- Resolves the transitions of a line's visible sequence into coloured cells.
-- Pure: colours arrive resolved, or through an injected function.

local layout = require 'seamline.layout'

local M = {}

local FILL, EDGE = layout.FILL, layout.EDGE

---What transitions read of a visible segment: its group, and the colours it shows at its edges.
---@class seamline.Side
---@field group 'left'|'center'|'right'
---@field half? -1|0|1 centre only: left of the line's middle centre entry, the middle one, or right of it
---@field bg_left? string visible background at the left edge
---@field bg_right? string
---@field fg_left? string visible foreground at the left edge
---@field fg_right? string
---@field transition? seamline.Cell[] replaces the line's `left` or `right` at boundaries it owns

---The line fields transitions read; `fill` is a resolved colour.
---@class seamline.TransitionLine
---@field transitions seamline.Transitions
---@field terminators? seamline.Terminators
---@field edges boolean
---@field fill? string

---@class seamline.BoundaryCell
---@field glyph string
---@field fg? string
---@field bg? string
---@field ink 'left'|'right'|'fg'

---@class seamline.Boundary
---@field after integer index in the sequence of the item before the boundary, 0 for the left edge
---@field owner? 'left'|'right' which neighbour owns the boundary; nil without cells
---@field cells seamline.BoundaryCell[]

local NONE = {}

---The terminator `side` of the group `el` belongs to, if the line sets one.
---@return seamline.Cell[]?
local function terminator(el, side, line)
    local by_group = line.terminators and line.terminators[el.group]
    return by_group and by_group[side]
end

---Finds the owner of the boundary between `a` and `b` and the style it draws in.
---@return boolean? owner_is_a nil: the boundary has no transition
---@return 'left'|'right'|nil style
local function owner(a, b, line)
    if a == EDGE then
        -- A terminator for the outer edge asks for a transition there, whatever `edges` says.
        if b == FILL or not (line.edges or terminator(b, 'left', line)) then
            return nil
        end
        return false, 'right'
    end
    if b == EDGE then
        if a == FILL or not (line.edges or terminator(a, 'right', line)) then
            return nil
        end
        return true, 'left'
    end
    if a == FILL then
        return false, 'right'
    end
    if b == FILL then
        return true, 'left'
    end
    if a.group == 'left' then
        return true, 'left'
    end
    if b.group == 'right' then
        return false, 'right'
    end
    -- Two centre segments: the one nearer the middle owns, facing away from it.
    if b.half <= 0 then
        return false, 'right'
    end
    return true, 'left'
end

local function color_right(el, line)
    if el == FILL or el == EDGE then
        return line.fill
    end
    return el.bg_right
end

local function color_left(el, line)
    if el == FILL or el == EDGE then
        return line.fill
    end
    return el.bg_left
end

---The cells drawn between `a` and `b`, without colours, and who owns them.
---@return seamline.Cell[] cells
---@return boolean? owner_is_a
---@return string? left_bg background on the left of the boundary
---@return string? right_bg
local function choose(a, b, line)
    local owner_is_a, style = owner(a, b, line)
    if owner_is_a == nil then
        return NONE
    end
    local lc, rc = color_right(a, line), color_left(b, line)
    if lc == rc then
        return line.transitions.same or NONE, owner_is_a, lc, rc
    end
    -- A boundary against a gap or an edge ends the owner's group, so its terminator applies there.
    local own, other, side
    if owner_is_a then
        own, other, side = a, b, 'right'
    else
        own, other, side = b, a, 'left'
    end
    local term = (other == FILL or other == EDGE) and terminator(own, side, line) or nil
    return term or own.transition or line.transitions[style], owner_is_a, lc, rc
end

---Cells of the boundary between two neighbours of the visible sequence, each a `seamline.Side`, `layout.FILL`
---or `layout.EDGE`.
---@param a seamline.Side|table
---@param b seamline.Side|table
---@param line seamline.TransitionLine
---@return integer
function M.width(a, b, line)
    return #(choose(a, b, line))
end

---The boundary between two neighbours of the visible sequence, each a `seamline.Side`, `layout.FILL` or
---`layout.EDGE`: its owner and its cells, coloured.
---@param a seamline.Side|table
---@param b seamline.Side|table
---@param line seamline.TransitionLine
---@return { owner?: 'left'|'right', cells: { glyph: string, fg?: string, bg?: string, ink: string }[] }
function M.boundary(a, b, line)
    local cells, owner_is_a, lc, rc = choose(a, b, line)
    local out = {}
    if #cells > 0 then
        local own_fg = owner_is_a and a.fg_right or not owner_is_a and b.fg_left or nil
        local other = owner_is_a and rc or lc
        for i, cell in ipairs(cells) do
            local fg, bg
            if cell.ink == 'left' then
                fg, bg = lc, rc
            elseif cell.ink == 'right' then
                fg, bg = rc, lc
            else
                fg, bg = own_fg, other
            end
            out[i] = { glyph = cell.glyph, fg = fg, bg = bg, ink = cell.ink }
        end
    end
    return { owner = #out > 0 and (owner_is_a and 'left' or 'right') or nil, cells = out }
end

---Resolves every boundary of a visible sequence, which holds the visible segments with `layout.FILL` for each gap
---and no edges: one boundary per position, from the left edge (`after = 0`) to the right (`after = #seq`).
---@param seq (seamline.Side|table)[]
---@param line seamline.TransitionLine
---@return seamline.Boundary[]
function M.resolve(seq, line)
    local boundaries, n = {}, #seq
    for k = 0, n do
        local a = k == 0 and EDGE or seq[k]
        local b = k == n and EDGE or seq[k + 1]
        local boundary = M.boundary(a, b, line)
        boundaries[k + 1] = { after = k, owner = boundary.owner, cells = boundary.cells }
    end
    return boundaries
end

---The visible sequence of a line: left segments, a gap, centre segments and a second gap if any, right segments.
---@param left seamline.Side[] visible segments only
---@param center seamline.Side[]
---@param right seamline.Side[]
---@return (seamline.Side|table)[]
function M.sequence(left, center, right)
    local seq = {}
    vim.list_extend(seq, left)
    seq[#seq + 1] = FILL
    if #center > 0 then
        vim.list_extend(seq, center)
        seq[#seq + 1] = FILL
    end
    vim.list_extend(seq, right)
    return seq
end

---Where each of `n` centre entries lies relative to the middle one, for `seamline.Side.half`.
---@param n integer
---@return (-1|0|1)[]
function M.halves(n)
    local halves = {}
    for i = 1, n do
        if 2 * i == n + 1 then
            halves[i] = 0
        else
            halves[i] = 2 * i < n + 1 and -1 or 1
        end
    end
    return halves
end

---The visible background and foreground of one chunk, as `edge_colors` describes.
local function visible(chunk, base_style, fill, color, force)
    local style = chunk.style
    local fg = force.fg or style.fg or base_style.fg
    local bg = force.bg or style.bg or base_style.bg
    local reverse = force.reverse
    if reverse == nil then
        reverse = style.reverse
    end
    if reverse == nil then
        reverse = base_style.reverse
    end
    local fg_c = fg and color(fg, 'fg') or nil
    local bg_c = bg and color(bg, 'bg') or fill
    if reverse then
        return fg_c, bg_c
    end
    return bg_c, fg_c
end

---The colours a segment visibly shows at its edges: each edge chunk's style merged over `base_style`, and
---`force` over both; a missing background is the line's fill, and `reverse` swaps foreground and background.
---@param rendered seamline.Rendered
---@param base_style? table
---@param fill? string resolved colour of the line's fill
---@param color fun(spec: string, which: 'fg'|'bg'): string? resolves a colour or a highlight group's colour
---@param force? table
---@return { bg_left?: string, bg_right?: string, fg_left?: string, fg_right?: string }
function M.edge_colors(rendered, base_style, fill, color, force)
    base_style = base_style or NONE
    force = force or NONE
    local chunks = rendered.chunks
    local bg_left, fg_left = visible(chunks[1], base_style, fill, color, force)
    local bg_right, fg_right = visible(chunks[#chunks], base_style, fill, color, force)
    return { bg_left = bg_left, bg_right = bg_right, fg_left = fg_left, fg_right = fg_right }
end

return M
