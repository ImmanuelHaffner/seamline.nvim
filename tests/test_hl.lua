local H = require 'tests.helpers'

local eq = MiniTest.expect.equality

-- Every case runs in a fresh child, since it defines highlight groups.
local child = H.new_child()
local T = H.new_set({ 'Highlights', 'Highlights/The group pool' }, { hooks = H.child_hooks(child) })

---Runs `code` in the child with `hl` bound to `seamline.hl` and the arguments as `...`.
local function run(code, ...)
    return child.lua('local hl = require "seamline.hl"\n' .. code, { ... })
end

-- A group's GUI definition; the `cterm` copy of its attributes Neovim adds is left out.
local function def(name)
    local d = child.api.nvim_get_hl(0, { name = name })
    d.cterm = nil
    return d
end

T['one style, one group'] = function()
    local names = run [[
        return {
            hl.group { fg = '#ff0000', bg = '#000000', bold = true },
            hl.group { bold = true, bg = '#000000', fg = '#ff0000' },
            hl.group { fg = '#ff0000', bg = '#000000', bold = true, italic = false, force = true },
        }
    ]]
    eq(names, { 'Seamline1', 'Seamline1', 'Seamline1' })
    eq(run 'return hl.size()', 1)
end

T['names follow the Seamline pattern'] = function()
    eq(run 'return { hl.group { fg = "#000001" }, hl.group { fg = "#000002" }, hl.group { bold = true } }', {
        'Seamline1',
        'Seamline2',
        'Seamline3',
    })
end

T['a group is defined from its resolved style'] = function()
    run [[
        vim.api.nvim_set_hl(0, 'Comment', { fg = '#123456' })
        hl.group { fg = 'Comment', bg = '#000000', bold = true, underline = false }
    ]]
    eq(def 'Seamline1', { fg = 0x123456, bg = 0, bold = true })
end

T['reverse swaps the visible background'] = function()
    run [[vim.api.nvim_set_hl(0, 'StatusLine', { fg = '#111111', bg = '#eeeeee', reverse = true })]]
    eq(run 'return { hl.color("StatusLine", "bg"), hl.color("StatusLine", "fg") }', { '#111111', '#eeeeee' })
end

T['linked groups are followed'] = function()
    run [[
        vim.api.nvim_set_hl(0, 'Target', { fg = '#aa0000', bg = '#00aa00' })
        vim.api.nvim_set_hl(0, 'Link', { link = 'Target' })
    ]]
    eq(run 'return { hl.color("Link", "fg"), hl.color("Link", "bg") }', { '#aa0000', '#00aa00' })
end

T['literal colours pass through and unknown groups resolve to nothing'] = function()
    eq(run 'return { hl.color("#ABCDEF", "bg"), hl.color("NoSuchGroup", "bg") }', { '#abcdef' })
end

T['a colour-scheme change re-resolves'] = function()
    run [[
        vim.api.nvim_set_hl(0, 'Accent', { fg = '#111111' })
        hl.color('Accent', 'fg')
        vim.api.nvim_set_hl(0, 'Accent', { fg = '#222222' })
    ]]
    eq(run 'return hl.color("Accent", "fg")', '#111111')
    eq(run 'hl.on_colorscheme() return hl.color("Accent", "fg")', '#222222')
end

T['pooled groups keep their names across a colour-scheme change'] = function()
    local name = run [[
        vim.api.nvim_set_hl(0, 'Accent', { fg = '#111111' })
        return hl.group { fg = 'Accent' }
    ]]
    run [[
        vim.cmd 'highlight clear'
        vim.api.nvim_set_hl(0, 'Accent', { fg = '#222222' })
        hl.on_colorscheme()
    ]]
    eq(def(name), {})
    eq(run 'return hl.group { fg = "Accent" }', name)
    eq(def(name), { fg = 0x222222 })
    eq(run 'return hl.size()', 1)
end

-- Creates `n` distinct styles, named in order Seamline1..n.
local MANY = [[
    local n = ...
    local names = {}
    for i = 1, n do
        names[i] = hl.group { fg = ('#%06x'):format(i) }
    end
    return names
]]

T['collection frees only names not live'] = function()
    run(MANY, 300)
    eq(run 'return hl.over_limit()', true)
    local freed = run [[
        local live = {}
        for i = 1, 10 do live['Seamline' .. i] = true end
        return hl.collect(live)
    ]]
    eq({ freed, run 'return hl.size()' }, { 290, 10 })
    for i = 1, 10 do
        eq(def('Seamline' .. i), { fg = i })
    end
    eq(def 'Seamline11', {})
    eq(def 'Seamline300', {})
    eq(run 'return hl.group { fg = "#ffffff" }', 'Seamline11')
end

T['live names are never reused'] = function()
    run(MANY, 300)
    run [[
        local live = {}
        for i = 1, 10 do live['Seamline' .. i] = true end
        hl.collect(live)
    ]]
    local names = run [[
        local names = {}
        for i = 1, 295 do names[i] = hl.group { bg = ('#%06x'):format(i) } end
        return names
    ]]
    for i, name in ipairs(names) do
        local n = tonumber(name:sub(9))
        eq(n > 10, true, { fail_reason = name .. ' is live' })
        eq(n, i <= 290 and i + 10 or 300 + i - 290)
    end
    eq(def 'Seamline5', { fg = 5 })
end

T['no collection at or below 256'] = function()
    run(MANY, 256)
    eq(run 'return hl.over_limit()', false)
    run 'hl.group { fg = "#fffffe" }'
    eq(run 'return hl.over_limit()', true)
end

T['reset clears every name'] = function()
    run(MANY, 5)
    run 'hl.collect { Seamline2 = true } hl.group { bg = "#000000" } hl.reset()'
    for i = 1, 5 do
        eq(def('Seamline' .. i), {})
    end
    eq(run 'return { hl.size(), hl.group { fg = "#000009" } }', { 0, 'Seamline1' })
end

T['a group defined while the statusline is evaluated is drawn at once'] = function()
    run [[
        _G.draw = function()
            return '%#' .. require('seamline.hl').group { fg = '#00ff00', bg = '#ff0000' } .. '#x'
        end
        vim.o.laststatus = 2
        vim.o.statusline = '%!v:lua.draw()'
        vim.cmd 'redrawstatus'
    ]]
    local cell = H.cells(child)[1]
    eq({ cell.text, cell.fg, cell.bg }, { 'x', '#00ff00', '#ff0000' })
end

T['property: the pool stays within the live names plus the limit'] = function()
    -- Each draw shows a random set of styles from a palette of 2000; after a draw the pool is collected when it is
    -- over the limit, as the draw path schedules it.
    local rng = H.rng()
    local draws = {}
    for d = 1, 40 do
        local styles = {}
        for k = 1, rng.int(1, 80) do
            styles[k] = rng.int(1, 2000)
        end
        draws[d] = styles
    end
    local report = run(
        [[
        local draws = ...
        local report = {}
        for d, styles in ipairs(draws) do
            local live, count = {}, 0
            for _, s in ipairs(styles) do
                local name = hl.group { fg = ('#%06x'):format(s) }
                if not live[name] then
                    live[name], count = true, count + 1
                end
            end
            if hl.over_limit() then
                hl.collect(live)
            end
            local defined, wrong = 0, 0
            for n = 1, 2400 do
                if next(vim.api.nvim_get_hl(0, { name = 'Seamline' .. n })) then
                    defined = defined + 1
                end
            end
            for _, s in ipairs(styles) do
                local name = hl.group { fg = ('#%06x'):format(s) }
                if vim.api.nvim_get_hl(0, { name = name }).fg ~= s then
                    wrong = wrong + 1
                end
            end
            report[d] = { size = hl.size(), live = count, defined = defined, wrong = wrong }
        end
        return report
    ]],
        draws
    )
    for d, r in ipairs(report) do
        local reason = ('draw %d (SEED=%d): %s'):format(d, rng.seed, vim.inspect(r))
        eq(r.size <= r.live + 256, true, { fail_reason = reason })
        eq(r.defined, r.size, { fail_reason = reason })
        eq(r.wrong, 0, { fail_reason = reason })
    end
end

return T
