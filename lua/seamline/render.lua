-- Turns content into styled chunks with display widths, and gives every segment one monotone `fit`.
-- Pure apart from the cache of measured raw widths.

local M = {}

---@class seamline.Chunk
---@field text string escaped text, or a raw statusline item
---@field width integer display cells
---@field style table the chunk's own style fields, unmerged; shared, never mutate
---@field click? string name of the segment's click handler

---@class seamline.Rendered
---@field chunks seamline.Chunk[]
---@field width integer

---@class seamline.Fitter
---@field natural? seamline.Rendered nil: the segment is hidden
---@field minimum? seamline.Rendered
---@field fit fun(width: number): seamline.Rendered?

local STYLE_FIELDS = {}
for _, f in ipairs {
    'fg',
    'bg',
    'sp',
    'bold',
    'italic',
    'underline',
    'undercurl',
    'underdouble',
    'underdotted',
    'underdashed',
    'strikethrough',
    'reverse',
    'standout',
    'nocombine',
    'altfont',
} do
    STYLE_FIELDS[f] = true
end

local NO_STYLE = {}

---The width `fit` is asked for to find a segment's natural width: the largest 32-bit integer, so a `fit` may do
---integer arithmetic on it, where `math.huge` would make `string.sub` return nothing in LuaJIT.
M.UNLIMITED = 2147483647

-- Widths of raw chunks that declare none, measured once per string; cleared when it grows past the bound,
-- since raw strings built from data could otherwise accumulate without limit.
local RAW_CACHE_LIMIT = 1024
local raw_widths, raw_count = {}, 0

local function raw_width(raw)
    local width = raw_widths[raw]
    if width == nil then
        if raw_count >= RAW_CACHE_LIMIT then
            raw_widths, raw_count = {}, 0
        end
        width = vim.api.nvim_eval_statusline(raw, { maxwidth = 0 }).width
        raw_widths[raw], raw_count = width, raw_count + 1
    end
    return width
end

local function escape(text)
    return (text:gsub('%%', '%%%%'))
end

local function text_chunk(text)
    return { text = escape(text), width = vim.api.nvim_strwidth(text), style = NO_STYLE }
end

local function is_count(v)
    return type(v) == 'number' and v >= 0 and v == math.floor(v) and v ~= math.huge
end

---@return seamline.Chunk?
local function table_chunk(chunk, i)
    local style, text, raw
    for k, v in pairs(chunk) do
        if k == 1 then
            text = v
        elseif k == 'raw' then
            raw = v
        elseif STYLE_FIELDS[k] then
            style = style or {}
            style[k] = v
        elseif k ~= 'width' and k ~= 'click' then
            error(('chunk %d: unknown field %s'):format(i, vim.inspect(k)), 0)
        end
    end
    if chunk.click ~= nil and type(chunk.click) ~= 'string' then
        error(('chunk %d: click must name a handler'):format(i), 0)
    end
    local out
    if raw ~= nil then
        if text ~= nil or type(raw) ~= 'string' then
            error(('chunk %d: raw must be a string, without text'):format(i), 0)
        end
        if chunk.width ~= nil and not is_count(chunk.width) then
            error(('chunk %d: width must be a non-negative integer'):format(i), 0)
        end
        if raw == '' then
            return nil
        end
        out = { text = raw, width = chunk.width or raw_width(raw) }
    else
        if type(text) ~= 'string' then
            error(('chunk %d: needs text, a string, or raw'):format(i), 0)
        end
        if chunk.width ~= nil then
            error(('chunk %d: width is only for raw chunks'):format(i), 0)
        end
        if text == '' then
            return nil
        end
        out = text_chunk(text)
    end
    out.style = style or NO_STYLE
    out.click = chunk.click
    return out
end

---Normalises content as `render` and `fit` return it; `nil` means hidden.
---Variants are not content: `M.fitter` unpacks them first.
---@param content any
---@return seamline.Rendered?
function M.content(content)
    if content == nil or content == false or content == '' then
        return nil
    end
    if type(content) == 'string' then
        local chunk = text_chunk(content)
        return { chunks = { chunk }, width = chunk.width }
    end
    if type(content) ~= 'table' then
        error(('content must be a string or a list of chunks, not a %s'):format(type(content)), 0)
    end
    if content.variants ~= nil then
        error('variants may only be returned by render, as its whole result', 0)
    end
    local n = #content
    for k in pairs(content) do
        if type(k) ~= 'number' or k < 1 or k > n or k ~= math.floor(k) then
            error(('content: unknown field %s (wrap a single chunk in a list)'):format(vim.inspect(k)), 0)
        end
    end
    local chunks, width = {}, 0
    for i = 1, n do
        local item = content[i]
        local chunk
        if type(item) == 'string' then
            chunk = item ~= '' and text_chunk(item) or nil
        elseif type(item) == 'table' then
            chunk = table_chunk(item, i)
        else
            error(('chunk %d: must be a string or a chunk table'):format(i), 0)
        end
        if chunk then
            chunks[#chunks + 1] = chunk
            width = width + chunk.width
        end
    end
    if #chunks == 0 then
        return nil
    end
    return { chunks = chunks, width = width }
end

---Normalises content, naming the segment in any error about its shape.
local function content_of(segment, content)
    local ok, result = pcall(M.content, content)
    if not ok then
        error(('segment %s: %s'):format(segment.name, result), 0)
    end
    return result
end

local function hidden()
    return nil
end

---Fitter over a fixed list of alternatives: the widest that fits, else the narrowest.
---@param alternatives seamline.Rendered[] widest first
---@return seamline.Fitter
local function choose(alternatives)
    local n = #alternatives
    if n == 0 then
        return { fit = hidden }
    end
    local narrowest = alternatives[n]
    return {
        natural = alternatives[1],
        minimum = narrowest,
        fit = function(width)
            for i = 1, n do
                if alternatives[i].width <= width then
                    return alternatives[i]
                end
            end
            return narrowest
        end,
    }
end

---Builds the unified `fit` of a segment's value: fixed and variant content from `render`, adaptive content
---from `fit`, memoised per width. Errors raised by `render` or `fit` themselves propagate unchanged.
---@param segment seamline.Segment
---@param value any
---@param ctx table the scope context
---@return seamline.Fitter
function M.fitter(segment, value, ctx)
    local user_fit = segment.fit
    if user_fit then
        local memo = {}
        local function fit(width)
            local rendered = memo[width]
            if rendered == nil then
                local content = user_fit(value, ctx, width)
                if type(content) == 'table' and content.variants ~= nil then
                    error(('segment %s: fit must not return variants, only content'):format(segment.name), 0)
                end
                rendered = content_of(segment, content) or false
                memo[width] = rendered
            end
            return rendered or nil
        end
        local natural = fit(M.UNLIMITED)
        if not natural then
            return { fit = hidden }
        end
        local strict = function(width)
            local rendered = fit(width)
            if not rendered then
                error(
                    ('segment %s: fit returned no content at width %d; it must return its narrowest content'):format(
                        segment.name,
                        width
                    ),
                    0
                )
            end
            return rendered
        end
        return { natural = natural, minimum = strict(0), fit = strict }
    end

    local content = value
    if segment.render then
        content = segment.render(value, ctx)
    end
    if type(content) == 'table' and content.variants ~= nil then
        if segment.width then
            error(('segment %s: a slot has one width, so render must not return variants'):format(segment.name), 0)
        end
        local variants = content.variants
        if type(variants) ~= 'table' then
            error(('segment %s: variants must be a list of content'):format(segment.name), 0)
        end
        local alternatives = {}
        for i, variant in ipairs(variants) do
            local rendered = content_of(segment, variant)
            if rendered then
                alternatives[#alternatives + 1] = { rendered = rendered, order = i }
            end
        end
        -- Widest first, so `fit` is monotone even if the variants were not listed in order.
        table.sort(alternatives, function(a, b)
            if a.rendered.width ~= b.rendered.width then
                return a.rendered.width > b.rendered.width
            end
            return a.order < b.order
        end)
        return choose(vim.tbl_map(function(a)
            return a.rendered
        end, alternatives))
    end
    local rendered = content_of(segment, content)
    if rendered and segment.width then
        -- The slot's group pads or truncates the content to its width when Neovim draws it.
        rendered = { chunks = rendered.chunks, width = segment.width }
    end
    return choose { rendered }
end

---Click markers to draw a segment with: `whole` opens a region around all of it, `names` around each chunk that
---names a handler; `close` ends a region.
---@class seamline.ClickMarkers
---@field whole? string
---@field names? table<string, string>
---@field close string

---Serialises rendered content: each chunk in its own style merged over `base_style`, then the base group again,
---so no chunk's colour leaks into what follows. A slot's content is wrapped in a group of its width, `%-n.n(…%)`,
---or `%n.n(…%)` when aligned right; its padding is drawn in the style of the chunk beside it, so the colour at
---the slot's edges is that of its first and last chunks however wide the content is. Click regions take no width.
---@param rendered seamline.Rendered
---@param base_style? table
---@param group_of fun(style: table): string highlight group of a merged style
---@param slot? { width: integer, align: 'left'|'right' }
---@param clicks? seamline.ClickMarkers
---@return string
function M.serialize(rendered, base_style, group_of, slot, clicks)
    base_style = base_style or NO_STYLE
    local parts, last = {}, nil
    -- Around the slot's group, so its padding is clickable too.
    if clicks and clicks.whole then
        parts[1] = clicks.whole
    end
    local names, close = clicks and clicks.names, clicks and clicks.close
    for i, chunk in ipairs(rendered.chunks) do
        local style = base_style
        if chunk.style ~= NO_STYLE then
            style = {}
            for k, v in pairs(base_style) do
                style[k] = v
            end
            for k, v in pairs(chunk.style) do
                style[k] = v
            end
        end
        local group = group_of(style)
        if group ~= last then
            parts[#parts + 1] = '%#' .. group .. '#'
            last = group
        end
        if i == 1 and slot then
            -- Opened after the first chunk's group, so padding on the left takes that group.
            local align = slot.align == 'right' and '' or '-'
            parts[#parts + 1] = ('%%%s%d.%d('):format(align, slot.width, slot.width)
        end
        local marker = names and chunk.click and names[chunk.click]
        if marker then
            parts[#parts + 1] = marker
        end
        parts[#parts + 1] = chunk.text
        if marker then
            parts[#parts + 1] = close
        end
    end
    if slot then
        -- Closed before the base group, so padding on the right takes the last chunk's group.
        parts[#parts + 1] = '%)'
    end
    if clicks and clicks.whole then
        parts[#parts + 1] = close
    end
    parts[#parts + 1] = '%#' .. group_of(base_style) .. '#'
    return table.concat(parts)
end

---Forgets measured raw widths.
function M.reset()
    raw_widths, raw_count = {}, 0
end

return M
