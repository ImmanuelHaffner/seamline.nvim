-- Validation and normalisation of the configuration passed to `setup`.
-- Pure: it reads the configuration and Neovim's list of autocmd events, and changes nothing.

local M = {}

---@class seamline.Cell
---@field glyph string
---@field ink 'left'|'right'|'fg'

---@class seamline.Transitions
---@field left seamline.Cell[]
---@field right seamline.Cell[]
---@field same? seamline.Cell[]

---Cells that end a group: each replaces the transition at the group's outer boundary on that side.
---@class seamline.GroupTerminators
---@field left? seamline.Cell[]
---@field right? seamline.Cell[]

---@class seamline.Terminators
---@field left? seamline.GroupTerminators
---@field center? seamline.GroupTerminators
---@field right? seamline.GroupTerminators

---@class seamline.Trigger
---@field event string
---@field pattern? string|string[]
---@field target? fun(args: table): any

---@class seamline.Segment
---@field name string
---@field provider function
---@field async boolean
---@field render? fun(value: any, ctx: table): any
---@field fit? fun(value: any, ctx: table, width: integer): any
---@field placeholder? any
---@field timeout integer
---@field retries integer
---@field retry_delay integer
---@field hl? table|function
---@field scope 'global'|'tab'|'win'|'buf'
---@field key? fun(ctx: table): string|number
---@field on seamline.Trigger[]
---@field every? integer|fun(value: any): integer?
---@field debounce? integer
---@field throttle? integer
---@field priority integer
---@field shrink integer
---@field transition? seamline.Cell[]
---@field width? integer
---@field align 'left'|'right'
---@field on_click? function|table<string, function>
---@field volatile boolean neither `on` nor `every` given: recomputed on every draw

---Fields a line entry overrides; `nil` where it keeps the segment's.
---@class seamline.Overrides
---@field hl? table|function
---@field priority? integer
---@field shrink? integer
---@field transition? seamline.Cell[]
---@field on_click? function|table<string, function>

---@class seamline.LineEntry
---@field name string
---@field overrides seamline.Overrides
---@field priority integer effective in this line
---@field shrink integer effective in this line

---@class seamline.Line
---@field when? fun(ctx: table): boolean
---@field left seamline.LineEntry[]
---@field center seamline.LineEntry[]
---@field right seamline.LineEntry[]
---@field fill string
---@field edges boolean
---@field transitions seamline.Transitions
---@field terminators seamline.Terminators
---@field centering 'window'|'gap'

---@class seamline.Config
---@field segments table<string, seamline.Segment>
---@field lines seamline.Line[]
---@field override_local boolean

M.DEFAULT_TRANSITIONS = {
    left = { { glyph = '\u{e0b0}', ink = 'left' } },
    right = { { glyph = '\u{e0b2}', ink = 'right' } },
    same = { { glyph = '\u{e0b1}', ink = 'fg' } },
}

local SETUP_FIELDS =
    { 'segments', 'lines', 'override_local', 'fill', 'edges', 'transitions', 'terminators', 'centering' }
local LINE_FIELDS = { 'when', 'left', 'center', 'right', 'fill', 'edges', 'transitions', 'terminators', 'centering' }
local SEGMENT_FIELDS = {
    'provider',
    'async',
    'render',
    'fit',
    'placeholder',
    'timeout',
    'retries',
    'retry_delay',
    'hl',
    'scope',
    'key',
    'on',
    'every',
    'debounce',
    'throttle',
    'priority',
    'shrink',
    'transition',
    'width',
    'align',
    'on_click',
}
local OVERRIDE_FIELDS = { 'hl', 'priority', 'shrink', 'transition', 'on_click' }
local COUNT_FIELDS = { 'timeout', 'retries', 'retry_delay', 'debounce', 'throttle', 'priority', 'shrink', 'width' }
local GROUPS = { 'left', 'center', 'right' }
local COLOR_FIELDS = { 'fg', 'bg', 'sp' }
local ATTRIBUTE_FIELDS = {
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

local function set(list)
    local s = {}
    for _, v in ipairs(list) do
        s[v] = true
    end
    return s
end

local SEGMENT_FIELD_SET = set(SEGMENT_FIELDS)
local OVERRIDE_FIELD_SET = set(OVERRIDE_FIELDS)

---Collects errors as `"<path>: <reason>"`.
---@class seamline.spec.Errors
---@field list string[]
local Errors = {}
Errors.__index = Errors

function Errors:add(path, reason, ...)
    table.insert(self.list, path .. ': ' .. reason:format(...))
end

local function sorted_keys(t)
    local keys = vim.tbl_keys(t)
    table.sort(keys, function(a, b)
        if type(a) == type(b) and (type(a) == 'number' or type(a) == 'string') then
            return a < b
        end
        return type(a) == 'number'
    end)
    return keys
end

local function field_path(path, key)
    if type(key) == 'number' then
        return ('%s[%d]'):format(path, key)
    end
    return path == '' and tostring(key) or path .. '.' .. tostring(key)
end

---Reports every key of `t` outside `allowed`; positional keys count unless `positional` allows them.
local function check_fields(errs, path, t, allowed, positional, hint)
    local allowed_set = set(allowed)
    for _, key in ipairs(sorted_keys(t)) do
        local is_positional = type(key) == 'number' and positional and key >= 1 and key <= positional
        if not (allowed_set[key] or is_positional) then
            errs:add(field_path(path, key), 'unknown field' .. (hint or ''))
        end
    end
end

local function is_count(v)
    return type(v) == 'number' and v >= 0 and v == math.floor(v) and v ~= math.huge
end

local function check_type(errs, path, v, kinds, what)
    if v ~= nil and not kinds[type(v)] then
        errs:add(path, 'must be %s', what)
        return false
    end
    return true
end

local FUNCTION = { ['function'] = true }
local BOOLEAN = { boolean = true }
local TABLE = { table = true }

local function check_enum(errs, path, v, values)
    if v ~= nil and not vim.list_contains(values, v) then
        local quoted = vim.tbl_map(function(s)
            return "'" .. s .. "'"
        end, values)
        errs:add(path, 'must be one of %s', table.concat(quoted, ', '))
    end
end

local function check_color(errs, path, v)
    if v == nil then
        return
    end
    local ok = type(v) == 'string' and v ~= ''
    if ok and v:sub(1, 1) == '#' then
        ok = v:match '^#%x%x%x%x%x%x$' ~= nil
    end
    if not ok then
        errs:add(path, 'must be #rrggbb or the name of a highlight group')
    end
end

local function check_style(errs, path, style, allow_force)
    if type(style) == 'function' then
        return
    end
    if not check_type(errs, path, style, TABLE, 'a style table or a function') then
        return
    end
    local allowed = vim.list_extend(vim.list_extend({}, COLOR_FIELDS), ATTRIBUTE_FIELDS)
    if allow_force then
        table.insert(allowed, 'force')
    end
    check_fields(
        errs,
        path,
        style,
        allowed,
        nil,
        (not allow_force and style.force ~= nil) and ' (only a line entry may force its hl)' or nil
    )
    for _, f in ipairs(COLOR_FIELDS) do
        check_color(errs, field_path(path, f), style[f])
    end
    for _, f in ipairs(ATTRIBUTE_FIELDS) do
        check_type(errs, field_path(path, f), style[f], BOOLEAN, 'a boolean')
    end
    if allow_force then
        check_type(errs, field_path(path, 'force'), style.force, BOOLEAN, 'a boolean')
    end
end

local function check_on_click(errs, path, v)
    if v == nil or type(v) == 'function' then
        return
    end
    if not check_type(errs, path, v, TABLE, 'a function or a table of named handlers') then
        return
    end
    for _, name in ipairs(sorted_keys(v)) do
        if type(name) ~= 'string' then
            errs:add(field_path(path, name), 'handler names must be strings')
        else
            check_type(errs, field_path(path, name), v[name], FUNCTION, 'a function')
        end
    end
end

---@return seamline.Cell[]|nil
local function normalize_cells(errs, path, cells)
    if type(cells) ~= 'table' then
        errs:add(path, 'must be a list of cells')
        return nil
    end
    check_fields(errs, path, cells, {}, #cells)
    local out = {}
    for i, cell in ipairs(cells) do
        local cell_path = field_path(path, i)
        if type(cell) ~= 'table' then
            errs:add(cell_path, "must be a cell { glyph, ink = 'left'|'right'|'fg' }")
        else
            check_fields(errs, cell_path, cell, { 'ink' }, 1)
            if type(cell[1]) ~= 'string' then
                errs:add(field_path(cell_path, 1), 'must be the glyph, a string')
            end
            if cell.ink == nil then
                errs:add(field_path(cell_path, 'ink'), 'is required')
            end
            check_enum(errs, field_path(cell_path, 'ink'), cell.ink, { 'left', 'right', 'fg' })
            out[i] = { glyph = cell[1], ink = cell.ink }
        end
    end
    return out
end

---@return seamline.Transitions|nil
local function normalize_transitions(errs, path, t)
    if not check_type(errs, path, t, TABLE, 'a table { left, right, same? }') then
        return nil
    end
    check_fields(errs, path, t, { 'left', 'right', 'same' })
    local out = {}
    for _, side in ipairs { 'left', 'right' } do
        if t[side] == nil then
            errs:add(field_path(path, side), 'is required')
        else
            out[side] = normalize_cells(errs, field_path(path, side), t[side])
        end
    end
    if t.same ~= nil then
        out.same = normalize_cells(errs, field_path(path, 'same'), t.same)
    end
    return out
end

---@return seamline.Terminators|nil
local function normalize_terminators(errs, path, t)
    if not check_type(errs, path, t, TABLE, 'a table { left?, center?, right? }') then
        return nil
    end
    check_fields(errs, path, t, GROUPS)
    local out = {}
    for _, group in ipairs(GROUPS) do
        local group_path = field_path(path, group)
        if check_type(errs, group_path, t[group], TABLE, 'a table { left?, right? }') and t[group] then
            check_fields(errs, group_path, t[group], { 'left', 'right' })
            local ends = {}
            for _, side in ipairs { 'left', 'right' } do
                if t[group][side] ~= nil then
                    ends[side] = normalize_cells(errs, field_path(group_path, side), t[group][side])
                end
            end
            out[group] = ends
        end
    end
    return out
end

local function check_event(errs, path, event)
    if type(event) ~= 'string' then
        errs:add(path, 'must be an event name')
    elseif vim.fn.exists('##' .. event) ~= 1 then
        errs:add(path, "unknown event '%s'", event)
    end
end

---@return seamline.Trigger[]
local function normalize_on(errs, path, on)
    if on == nil then
        return {}
    end
    if type(on) == 'string' then
        check_event(errs, path, on)
        return { { event = on } }
    end
    if type(on) ~= 'table' then
        errs:add(path, 'must be an event name or a list of triggers')
        return {}
    end
    check_fields(errs, path, on, {}, #on, ' (wrap each trigger in a table)')
    local triggers = {}
    for i, item in ipairs(on) do
        local item_path = field_path(path, i)
        if type(item) == 'string' then
            check_event(errs, item_path, item)
            table.insert(triggers, { event = item })
        elseif type(item) == 'table' then
            check_fields(errs, item_path, item, { 'pattern', 'target' }, 1)
            check_event(errs, field_path(item_path, 1), item[1])
            local pattern_path = field_path(item_path, 'pattern')
            if type(item.pattern) == 'table' then
                for j, p in ipairs(item.pattern) do
                    check_type(errs, field_path(pattern_path, j), p, { string = true }, 'a string')
                end
            else
                check_type(errs, pattern_path, item.pattern, { string = true, table = true }, 'a string or a list')
            end
            check_type(errs, field_path(item_path, 'target'), item.target, FUNCTION, 'a function')
            table.insert(triggers, { event = item[1], pattern = item.pattern, target = item.target })
        else
            errs:add(item_path, 'must be an event name or a trigger { event, pattern = ..., target = ... }')
        end
    end
    return triggers
end

---@return seamline.Segment|nil
local function normalize_segment(errs, path, name, raw)
    if type(raw) ~= 'table' then
        errs:add(path, 'must be a table')
        return nil
    end
    local before = #errs.list
    check_fields(errs, path, raw, SEGMENT_FIELDS)

    if raw.provider == nil then
        errs:add(field_path(path, 'provider'), 'is required')
    end
    check_type(errs, field_path(path, 'provider'), raw.provider, FUNCTION, 'a function')
    check_type(errs, field_path(path, 'async'), raw.async, BOOLEAN, 'a boolean')
    for _, f in ipairs { 'render', 'fit', 'key' } do
        check_type(errs, field_path(path, f), raw[f], FUNCTION, 'a function')
    end
    for _, f in ipairs(COUNT_FIELDS) do
        if raw[f] ~= nil and not is_count(raw[f]) then
            errs:add(field_path(path, f), 'must be a non-negative integer')
        end
    end
    if raw.every ~= nil and type(raw.every) ~= 'function' and not (is_count(raw.every) and raw.every > 0) then
        errs:add(field_path(path, 'every'), 'must be a positive integer or a function')
    end
    if raw.hl ~= nil then
        check_style(errs, field_path(path, 'hl'), raw.hl, false)
    end
    check_enum(errs, field_path(path, 'scope'), raw.scope, { 'global', 'tab', 'win', 'buf' })
    check_enum(errs, field_path(path, 'align'), raw.align, { 'left', 'right' })
    check_on_click(errs, field_path(path, 'on_click'), raw.on_click)
    local transition = raw.transition ~= nil and normalize_cells(errs, field_path(path, 'transition'), raw.transition)
        or nil
    local on = normalize_on(errs, field_path(path, 'on'), raw.on)

    if raw.render ~= nil and raw.fit ~= nil then
        errs:add(field_path(path, 'fit'), 'cannot be combined with render')
    end
    if raw.width ~= nil then
        for _, f in ipairs { 'fit', 'shrink' } do
            if raw[f] ~= nil then
                errs:add(field_path(path, f), 'cannot be combined with width (a slot has no slack)')
            end
        end
    end
    if raw.debounce ~= nil and raw.throttle ~= nil then
        errs:add(field_path(path, 'throttle'), 'cannot be combined with debounce')
    end

    local priority = raw.priority == nil and 50 or raw.priority
    local shrink = raw.shrink == nil and priority or raw.shrink
    if is_count(priority) and is_count(shrink) and shrink > priority then
        errs:add(field_path(path, 'shrink'), 'must not exceed priority (%d)', priority)
    end

    if #errs.list > before then
        return nil
    end
    ---@type seamline.Segment
    return {
        name = name,
        provider = raw.provider,
        async = raw.async == true,
        render = raw.render,
        fit = raw.fit,
        placeholder = raw.placeholder,
        timeout = raw.timeout or 10000,
        retries = raw.retries or 2,
        retry_delay = raw.retry_delay or 1000,
        hl = type(raw.hl) == 'table' and vim.deepcopy(raw.hl) or raw.hl,
        scope = raw.scope or 'buf',
        key = raw.key,
        on = on,
        every = raw.every,
        debounce = raw.debounce,
        throttle = raw.throttle,
        priority = priority,
        shrink = shrink,
        transition = transition,
        width = raw.width,
        align = raw.align or 'left',
        on_click = type(raw.on_click) == 'table' and vim.deepcopy(raw.on_click) or raw.on_click,
        -- An explicit empty `on` declares a constant value; only leaving out both fields makes a segment volatile.
        volatile = raw.on == nil and raw.every == nil,
    }
end

---@param raw_segments table raw segment specifications, to tell unknown names from invalid segments
---@param segments table<string, seamline.Segment> the segments that passed validation
---@return seamline.LineEntry|nil
local function normalize_entry(errs, path, raw, raw_segments, segments)
    if type(raw) == 'string' then
        raw = { raw }
    end
    if type(raw) ~= 'table' then
        errs:add(path, 'must be a segment name or a table { name, ... }')
        return nil
    end
    local name = raw[1]
    if type(name) ~= 'string' then
        errs:add(field_path(path, 1), 'must be the name of a segment')
        return nil
    end
    if raw_segments[name] == nil then
        errs:add(path, "unknown segment '%s'", name)
        return nil
    end
    for _, key in ipairs(sorted_keys(raw)) do
        if SEGMENT_FIELD_SET[key] and not OVERRIDE_FIELD_SET[key] then
            errs:add(field_path(path, key), 'cannot be overridden per line')
        elseif not (OVERRIDE_FIELD_SET[key] or key == 1) then
            errs:add(field_path(path, key), 'unknown field')
        end
    end
    for _, f in ipairs { 'priority', 'shrink' } do
        if raw[f] ~= nil and not is_count(raw[f]) then
            errs:add(field_path(path, f), 'must be a non-negative integer')
        end
    end
    if raw.hl ~= nil then
        check_style(errs, field_path(path, 'hl'), raw.hl, true)
    end
    check_on_click(errs, field_path(path, 'on_click'), raw.on_click)
    local transition = raw.transition ~= nil and normalize_cells(errs, field_path(path, 'transition'), raw.transition)
        or nil

    local segment = segments[name]
    if not segment then
        return nil -- already reported under segments
    end
    if segment.width ~= nil and raw.shrink ~= nil then
        errs:add(field_path(path, 'shrink'), 'cannot be combined with width (a slot has no slack)')
        return nil
    end
    local priority = raw.priority or segment.priority
    local shrink = raw.shrink
    if shrink == nil then
        shrink = raw_segments[name].shrink ~= nil and segment.shrink or priority
    end
    if is_count(priority) and is_count(shrink) and shrink > priority then
        if raw.shrink ~= nil then
            errs:add(field_path(path, 'shrink'), 'must not exceed priority (%d)', priority)
        else
            errs:add(field_path(path, 'priority'), "must not be below the segment's shrink (%d)", shrink)
        end
    end
    return {
        name = name,
        overrides = {
            hl = type(raw.hl) == 'table' and vim.deepcopy(raw.hl) or raw.hl,
            priority = raw.priority,
            shrink = raw.shrink,
            transition = transition,
            on_click = type(raw.on_click) == 'table' and vim.deepcopy(raw.on_click) or raw.on_click,
        },
        priority = priority,
        shrink = shrink,
    }
end

---Validates and fills in the fields of a line, or of `setup` itself, that lines inherit.
local function look(errs, path, raw, inherited)
    check_color(errs, field_path(path, 'fill'), raw.fill)
    check_type(errs, field_path(path, 'edges'), raw.edges, BOOLEAN, 'a boolean')
    check_enum(errs, field_path(path, 'centering'), raw.centering, { 'window', 'gap' })
    local transitions = inherited.transitions
    if raw.transitions ~= nil then
        transitions = normalize_transitions(errs, field_path(path, 'transitions'), raw.transitions)
    end
    local terminators = inherited.terminators
    if raw.terminators ~= nil then
        terminators = normalize_terminators(errs, field_path(path, 'terminators'), raw.terminators)
    end
    local edges = inherited.edges
    if raw.edges ~= nil then
        edges = raw.edges
    end
    return {
        fill = raw.fill or inherited.fill,
        edges = edges,
        centering = raw.centering or inherited.centering,
        transitions = transitions and vim.deepcopy(transitions),
        terminators = terminators and vim.deepcopy(terminators),
    }
end

---@return seamline.Line|nil
local function normalize_line(errs, path, raw, inherited, raw_segments, segments)
    if type(raw) ~= 'table' then
        errs:add(path, 'must be a table')
        return nil
    end
    check_fields(errs, path, raw, LINE_FIELDS)
    check_type(errs, field_path(path, 'when'), raw.when, FUNCTION, 'a function')
    local line = look(errs, path, raw, inherited)
    line.when = raw.when
    local count, malformed = 0, false
    for _, group in ipairs(GROUPS) do
        local group_path = field_path(path, group)
        local entries = {}
        if not check_type(errs, group_path, raw[group], TABLE, 'a list of line entries') then
            malformed = true
        elseif raw[group] then
            check_fields(errs, group_path, raw[group], {}, #raw[group])
            for i, entry in ipairs(raw[group]) do
                count = count + 1
                table.insert(entries, normalize_entry(errs, field_path(group_path, i), entry, raw_segments, segments))
            end
        end
        line[group] = entries
    end
    if count == 0 and not malformed then
        errs:add(path, 'has no entries')
    end
    return line
end

---Validates `opts` and returns the configuration with every default filled in, or `nil` and every error found.
---@param opts any
---@return seamline.Config|nil config
---@return string[] errors
function M.normalize(opts)
    local errs = setmetatable({ list = {} }, Errors)
    opts = opts == nil and {} or opts
    if type(opts) ~= 'table' then
        errs:add('opts', 'must be a table')
        return nil, errs.list
    end
    check_fields(errs, '', opts, SETUP_FIELDS)
    check_type(errs, 'override_local', opts.override_local, BOOLEAN, 'a boolean')

    local raw_segments = {}
    local segments = {}
    if check_type(errs, 'segments', opts.segments, TABLE, 'a table of segments by name') and opts.segments then
        raw_segments = opts.segments
        for _, name in ipairs(sorted_keys(raw_segments)) do
            local path = field_path('segments', name)
            if type(name) ~= 'string' then
                errs:add(path, 'segment names must be strings')
            else
                segments[name] = normalize_segment(errs, path, name, raw_segments[name])
            end
        end
    end

    local inherited = look(errs, '', opts, {
        fill = 'StatusLine',
        edges = false,
        centering = 'window',
        transitions = M.DEFAULT_TRANSITIONS,
        terminators = {},
    })
    local lines = {}
    if check_type(errs, 'lines', opts.lines, TABLE, 'a list of lines') and opts.lines then
        check_fields(errs, 'lines', opts.lines, {}, #opts.lines)
        for i, raw in ipairs(opts.lines) do
            lines[i] = normalize_line(errs, field_path('lines', i), raw, inherited, raw_segments, segments)
        end
    end

    if #errs.list > 0 then
        return nil, errs.list
    end
    return { segments = segments, lines = lines, override_local = opts.override_local == true }, {}
end

return M
