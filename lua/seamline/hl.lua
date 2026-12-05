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
-- Styles are found through a trie, by `fg`, `bg` and `sp` and then a bit mask of the attributes set, so a lookup
-- builds no string: it runs on every draw that misses the memo, for every chunk and transition cell.
local trie = {} ---@type table
local entries = {} ---@type table<{ name: string, generation: integer, node: table, mask: integer }, true>
local free = {} ---@type string[] cleared names, the lowest number last
local size = 0
local last_number = 0
local generation = 0
-- Advanced whenever a pooled name may have changed what it draws: a colour-scheme change or a collection.
local epoch = 0
local NONE = {}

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

---The trie node of a style's colour specs, created when missing, and the mask of the attributes it sets to `true`;
---an attribute set to `false` looks like an unset one, so it does not make a new style.
local function node_of(style)
    local node = trie
    for _, f in ipairs(COLORS) do
        local k = style[f]
        if k == nil then
            k = NONE
        end
        local next = node[k]
        if not next then
            next = {}
            node[k] = next
        end
        node = next
    end
    local mask, bit = 0, 1
    for _, a in ipairs(ATTRS) do
        if style[a] then
            mask = mask + bit
        end
        bit = bit * 2
    end
    return node, mask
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
    local node, mask = node_of(style)
    local entry = node[mask]
    if not entry then
        local name = table.remove(free)
        if not name then
            last_number = last_number + 1
            name = PREFIX .. last_number
        end
        entry = { name = name, generation = -1, node = node, mask = mask }
        node[mask] = entry
        entries[entry] = true
        size = size + 1
    end
    if entry.generation ~= generation then
        define(entry.name, style)
        entry.generation = generation
    end
    return entry.name
end

---A number that changes whenever a group name handed out before may draw differently or have been freed, so text
---that names groups and is cached across draws must be rebuilt.
---@return integer
function M.epoch()
    return epoch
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
    for entry in pairs(entries) do
        if not live[entry.name] then
            vim.api.nvim_set_hl(0, entry.name, {})
            entry.node[entry.mask] = nil
            entries[entry] = nil
            free[#free + 1] = entry.name
            freed = freed + 1
        end
    end
    size = size - freed
    table.sort(free, function(a, b)
        return tonumber(a:sub(#PREFIX + 1)) > tonumber(b:sub(#PREFIX + 1))
    end)
    if freed > 0 then
        epoch = epoch + 1
    end
    return freed
end

---Forgets resolved colours, and has every pooled group redefined when it is next used.
function M.on_colorscheme()
    colors = { fg = {}, bg = {}, sp = {} }
    generation = generation + 1
    epoch = epoch + 1
end

---Clears every name the pool has handed out and empties it.
function M.reset()
    for n = 1, last_number do
        vim.api.nvim_set_hl(0, PREFIX .. n, {})
    end
    colors = { fg = {}, bg = {}, sp = {} }
    trie, entries, free, size, last_number = {}, {}, {}, 0, 0
    epoch = epoch + 1
end

return M
