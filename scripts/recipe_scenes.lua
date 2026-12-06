-- Scenes of the images in `recipes/README.md`: every segment recipe in its variants, and every line recipe at three
-- widths, drawn from stub values so the images do not depend on the machine. `scripts/screenshots.lua` runs it.

local root = ...
local FRAME = '#1f232b'
local HOME = vim.env.HOME

local function recipe(path)
    return dofile(root .. '/recipes/' .. path .. '.lua')
end

local function fixed(value)
    return function()
        return value
    end
end

---`spec` with its provider replaced by one returning `value` at once.
local function stub(spec, value)
    local s = vim.deepcopy(spec)
    s.provider, s.async, s.placeholder = fixed(value), nil, nil
    s.timeout, s.retries, s.retry_delay = nil, nil, nil
    return s
end

local function width_of(content)
    if type(content) == 'string' then
        return vim.api.nvim_strwidth(content)
    end
    local w = 0
    for _, chunk in ipairs(content) do
        w = w + vim.api.nvim_strwidth(type(chunk) == 'table' and (chunk[1] or '') or chunk)
    end
    return w
end

---A segment recipe alone on a line, once per row: `{ caption, value, variant = k }` draws variant `k` of what the
---segment renders for `value`, `{ caption, value, columns = n }` lays it out in `n` columns, and a row with neither
---draws it at its natural width.
local function segment(name, rows)
    local spec = recipe('segments/' .. name)
    -- Neovim keeps 'columns' at 12 or more, so a blank spacer on the right takes up the columns a narrow variant
    -- leaves; it borders the fill without a transition, and trimming removes it.
    local SPACER = 40
    local spacer = {
        scope = 'global',
        on = {},
        provider = fixed(true),
        render = fixed((' '):rep(SPACER)),
        hl = { bg = FRAME },
        priority = 100,
    }
    local transitions = { left = { { '\u{e0b0}', ink = 'left' } }, right = {} }
    local out = {}
    for i, r in ipairs(rows) do
        local columns = r.columns or 120
        if r.variant then
            -- One column for the chevron into the fill.
            columns = width_of(spec.render(r[2], {}).variants[r.variant]) + 1
        end
        out[i] = {
            caption = r[1],
            columns = columns + SPACER,
            trim = true,
            opts = {
                fill = FRAME,
                transitions = transitions,
                segments = { [name] = stub(spec, r[2]), spacer = spacer },
                lines = { { left = { name }, right = { 'spacer' } } },
            },
        }
    end
    return { name = name, dir = 'recipes/images/segments', rows = out }
end

-- Values of the core segments in the line recipes. `percent` and `showcmd` draw Neovim's own items.
local VALUES = {
    mode = 'NORMAL',
    cwd = '~/src/seamline.nvim',
    git = 'main',
    file = { path = HOME .. '/src/seamline.nvim/lua/seamline/layout.lua', modified = true, readonly = false },
    macro = 'q',
    lsp = { message = 'lua_ls: Indexing (42%)', frame = '⠹' },
    diagnostics = { 2, 5 },
    search = { current = 3, total = 12 },
    cursor = { line = 108, col = 17 },
}
local LIVE = { percent = true, showcmd = true }

---Every segment of `opts` with its value from `values`; a segment with neither a value nor a live item is an error,
---so a new recipe cannot draw machine-dependent data.
local function stubbed(opts, values)
    local o = vim.deepcopy(opts)
    for name, spec in pairs(o.segments) do
        if values[name] ~= nil then
            o.segments[name] = stub(spec, values[name])
        elseif not LIVE[name] then
            error(('no stub value for segment %s'):format(name))
        end
    end
    return o
end

local function line(name, inactive)
    local opts = stubbed(recipe('lines/' .. name), VALUES)
    local rows = {}
    for i, columns in ipairs { 110, 80, 52 } do
        rows[i] = { caption = columns .. ' cols', columns = columns, opts = opts }
    end
    if inactive then
        rows[#rows + 1] = { caption = 'inactive', columns = 110, opts = opts, inactive = true }
    end
    return { name = name, dir = 'recipes/images/lines', rows = rows }
end

local function special()
    local spec = recipe 'lines/special'
    local values = {
        tree = HOME .. '/src/seamline.nvim',
        oil = '~/src/seamline.nvim/lua/',
        quickfix = { loclist = false, title = ':grep TODO', size = 12 },
        terminal = { title = 'htop', job = 3 },
        help = 'seamline',
    }
    local opts = stubbed(spec, values)
    local captions = { 'file tree', 'oil', 'quickfix', 'terminal', 'help' }
    local rows = {}
    for i, l in ipairs(opts.lines) do
        local alone = vim.deepcopy(opts)
        l.when = nil
        alone.fill = '#3b4252'
        alone.lines = { l }
        rows[i] = { caption = captions[i], columns = 64, opts = alone }
    end
    return { name = 'special', dir = 'recipes/images/lines', rows = rows }
end

return {
    segment('encoding', { { 'latin1, dos', 'latin1 · dos' }, { 'with BOM', 'utf-8 BOM' } }),
    segment('filetype', {
        { 'devicons', { filetype = 'lua', icon = '\u{e620}', color = '#51a0cf' } },
        { 'narrow', { filetype = 'lua', icon = '\u{e620}', color = '#51a0cf' }, variant = 2 },
        { 'no devicons', { filetype = 'lua' } },
    }),
    segment('indent', {
        { 'spaces', { tabs = false, width = 4 } },
        { 'narrow', { tabs = false, width = 4 }, variant = 2 },
        { 'tabs', { tabs = true, width = 8 } },
        { 'narrow', { tabs = true, width = 8 }, variant = 2 },
    }),
    segment('options', {
        {
            'all set',
            { { long = 'spell:en_gb', short = 'S' }, { long = 'wrap', short = 'W' }, { long = 'list', short = 'L' } },
        },
        {
            'narrow',
            { { long = 'spell:en_gb', short = 'S' }, { long = 'wrap', short = 'W' }, { long = 'list', short = 'L' } },
            variant = 2,
        },
        { 'wrap only', { { long = 'wrap', short = 'W' } } },
    }),
    segment('lsp_clients', {
        { 'names', { 'copilot', 'lua_ls' } },
        { 'narrower', { 'copilot', 'lua_ls' }, variant = 2 },
        { 'narrowest', { 'copilot', 'lua_ls' }, variant = 3 },
    }),
    segment('git_status', {
        { 'all kinds', { staged = 2, modified = 3, untracked = 1 } },
        { 'narrow', { staged = 2, modified = 3, untracked = 1 }, variant = 2 },
        { 'modified only', { staged = 0, modified = 4, untracked = 0 } },
    }),
    segment('gitsigns', {
        { 'all kinds', { added = 12, changed = 3, removed = 7 } },
        { 'narrow', { added = 12, changed = 3, removed = 7 }, variant = 2 },
        { 'added only', { added = 5, changed = 0, removed = 0 } },
    }),
    segment('words', { { 'words', 1234 }, { 'narrow', 1234, variant = 2 } }),
    segment('scrollbar', { { 'top', 1 }, { 'a third', 3 }, { 'two thirds', 6 }, { 'bottom', 8 } }),
    segment('clock', { { 'clock', '14:27' } }),
    segment('remote', { { 'over ssh', 'build-07' }, { 'narrow', 'build-07', variant = 2 } }),
    segment('lazy_updates', { { 'updates', 5 }, { 'narrow', 5, variant = 2 } }),
    segment('mode_compact', {
        { 'normal', 'NORMAL' },
        { 'narrow', 'NORMAL', variant = 2 },
        { 'insert', 'INSERT' },
        { 'narrow', 'INSERT', variant = 2 },
    }),
    line('powerline', true),
    line 'bubbles',
    line 'slanted',
    line('minimal', true),
    line 'global',
    special(),
}
