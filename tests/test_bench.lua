local H = require 'tests.helpers'

local eq = MiniTest.expect.equality

local child = H.new_child()
local T = H.new_set({ 'Testing and performance' }, { hooks = H.child_hooks(child) })

-- Loads the benchmark harness in the child without running it, and sets the bench line up; `_G.bench` is the
-- harness and `_G.scenarios` its scenarios by name.
local LOAD = [[
    vim.g.seamline_bench_no_main = true
    _G.notes = {}
    vim.notify = function(msg, level) table.insert(_G.notes, { msg = msg, level = level }) end
    _G.bench = dofile(...)
    _G.scenarios = {}
    for _, s in ipairs(_G.bench.scenarios()) do _G.scenarios[s.name] = s end
]]

local function load()
    child.lua(LOAD, { H.root .. '/bench/run.lua' })
end

T['the bench line is a valid configuration'] = function()
    local errs = child.lua(
        [[
        vim.g.seamline_bench_no_main = true
        package.path = ... .. '/?.lua;' .. package.path
        local line = require 'bench.line'
        local spec = require 'seamline.spec'
        local captured
        local setup = require('seamline').setup
        require('seamline').setup = function(opts) captured = opts return setup(opts) end
        line.setup()
        local _, errs = spec.normalize(captured)
        return errs
    ]],
        { H.root }
    )
    eq(errs, {})
end

T['the bench line draws all fifteen segments seamless'] = function()
    load()
    eq(child.lua_get '_G.notes', {})
    local line = H.line(child)
    eq(#line.names, 15)
    eq(#line.cells, 200)
end

---Counts layout solves and slot re-renders while scenario `name` runs once.
local function exercise(name)
    return child.lua(
        [[
        local layout, compose = require 'seamline.layout', require 'seamline.compose'
        local solve, slot = layout.solve, compose.slot
        local counts = { solve = 0, slot = 0 }
        layout.solve = function(...) counts.solve = counts.solve + 1 return solve(...) end
        compose.slot = function(...) counts.slot = counts.slot + 1 return slot(...) end
        local s = _G.scenarios[...]
        for _ = 1, 3 do
            if s.prepare then s.prepare() end
            s.run()
        end
        layout.solve, compose.slot = solve, slot
        return counts
    ]],
        { name }
    )
end

T['every scenario exercises its path'] = function()
    load()
    eq(exercise 'Memo hit', { solve = 0, slot = 0 })
    eq(exercise 'Slot splice', { solve = 0, slot = 3 })
    eq(exercise('Full draw').solve, 3)
    eq(exercise('Layout').solve, 3)
    eq(exercise('Narrow layout').solve, 3)
end

T['the rich line draws seamless, and a cursor move lays it out again'] = function()
    child.lua(
        [[
        vim.g.seamline_bench_no_main = true
        _G.notes = {}
        vim.notify = function(msg, level) table.insert(_G.notes, { msg = msg, level = level }) end
        _G.bench = dofile(...)
        _G.scenarios = {}
        for _, s in ipairs(_G.bench.rich_scenarios()) do _G.scenarios[s.name] = s end
    ]],
        { H.root .. '/bench/run.lua' }
    )
    eq(child.lua_get '_G.notes', {})
    eq(#H.line(child).names, 13)
    eq(exercise 'Rich memo hit', { solve = 0, slot = 0 })
    eq(exercise('Rich cursor move').solve, 3)
end

T['the narrow scenario sheds and refills'] = function()
    load()
    local widths = child.lua [[
        local layout = require 'seamline.layout'
        local solve, seen = layout.solve, nil
        layout.solve = function(items, budget, bw)
            local r = solve(items, budget, bw)
            local hidden, shrunk = 0, 0
            for _, item in ipairs(items) do
                local w = r.widths[item.id]
                if w == false then hidden = hidden + 1 elseif w < item.natural then shrunk = shrunk + 1 end
            end
            seen = { hidden = hidden, shrunk = shrunk }
            return r
        end
        _G.scenarios['Narrow layout'].run()
        layout.solve = solve
        return seen
    ]]
    eq(widths.hidden > 0 and widths.shrunk > 0, true)
end

return T
