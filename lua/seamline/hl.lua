-- Resolves colours, and maps styles to a bounded pool of highlight groups named `Seamline<n>`.

local M = {}

---Above this many pooled names, the caller schedules a collection.
M.LIMIT = 256

local PREFIX = 'Seamline'
local COLORS = { 'fg', 'bg', 'sp' }
local ATTRS = {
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
}

-- Resolved colours by `which` and spec; `false` records a spec that resolves to nothing.
local colors = { fg = {}, bg = {}, sp = {} }

-- The pool. `generation` advances on every colour-scheme change; an entry defined in an older one is redefined
-- the next time it is used, since its colours may have changed and the scheme's `:highlight clear` emptied it.
local by_key = {} ---@type table<string, { name: string, generation: integer }>
local free = {} ---@type string[] cleared names, the lowest number last
local size = 0
local last_number = 0
local generation = 0

---The visible colour `which` of `spec`: a `#rrggbb` literal, or the colour of the highlight group of that name,
---links followed, with foreground and background swapped when the group sets `reverse`. Cached until the next
---colour-scheme change.
---@param spec string
---@param which 'fg'|'bg'|'sp'
---@return string? color `#rrggbb`, lower case
function M.color(spec, which)
    local cache = colors[which]
    local c = cache[spec]
    if c == nil then
        if spec:sub(1, 1) == '#' then
            c = spec:lower()
        else
            local hl = vim.api.nvim_get_hl(0, { name = spec, link = false })
            local field = which
            if hl.reverse and which ~= 'sp' then
                field = which == 'fg' and 'bg' or 'fg'
            end
            c = hl[field] and ('#%06x'):format(hl[field]) or false
        end
        cache[spec] = c
    end
    return c or nil
end

---A style's identity: its colour specs and the attributes it sets, in a fixed order. Attributes set to `false`
---look like unset ones, so they do not count.
local function key_of(style)
    local parts = {}
    for _, f in ipairs(COLORS) do
        if style[f] ~= nil then
            parts[#parts + 1] = f .. '=' .. style[f]
        end
    end
    for _, a in ipairs(ATTRS) do
        if style[a] then
            parts[#parts + 1] = a
        end
    end
    return table.concat(parts, ';')
end

local function define(name, style)
    local def = {}
    for _, f in ipairs(COLORS) do
        if style[f] ~= nil then
            def[f] = M.color(style[f], f)
        end
    end
    for _, a in ipairs(ATTRS) do
        if style[a] then
            def[a] = true
        end
    end
    vim.api.nvim_set_hl(0, name, def)
end

---The highlight group drawing `style`, a table of colour specs (`fg`, `bg`, `sp`) and attributes; other fields
---are ignored. Equal styles share one group; a new style takes a cleared name, or the next number.
---@param style table
---@return string
function M.group(style)
    local key = key_of(style)
    local entry = by_key[key]
    if not entry then
        local name = table.remove(free)
        if not name then
            last_number = last_number + 1
            name = PREFIX .. last_number
        end
        entry = { name = name, generation = -1 }
        by_key[key] = entry
        size = size + 1
    end
    if entry.generation ~= generation then
        define(entry.name, style)
        entry.generation = generation
    end
    return entry.name
end

---Number of names currently holding a style.
---@return integer
function M.size()
    return size
end

---Whether the pool has grown past `M.LIMIT`, so a collection is due.
---@return boolean
function M.over_limit()
    return size > M.LIMIT
end

---Clears every pooled name not in `live` and makes it free for reuse. Never call it while a stored statusline
---string may name a group outside `live`: redefining a name recolours everything drawn with it.
---@param live table<string, true> names referred to by stored statusline strings
---@return integer freed
function M.collect(live)
    local freed = 0
    for key, entry in pairs(by_key) do
        if not live[entry.name] then
            vim.api.nvim_set_hl(0, entry.name, {})
            by_key[key] = nil
            free[#free + 1] = entry.name
            freed = freed + 1
        end
    end
    size = size - freed
    table.sort(free, function(a, b)
        return tonumber(a:sub(#PREFIX + 1)) > tonumber(b:sub(#PREFIX + 1))
    end)
    return freed
end

---Forgets resolved colours, and has every pooled group redefined when it is next used.
function M.on_colorscheme()
    colors = { fg = {}, bg = {}, sp = {} }
    generation = generation + 1
end

---Clears every name the pool has handed out and empties it.
function M.reset()
    for n = 1, last_number do
        vim.api.nvim_set_hl(0, PREFIX .. n, {})
    end
    colors = { fg = {}, bg = {}, sp = {} }
    by_key, free, size, last_number = {}, {}, 0, 0
end

return M
