-- Measures the draw path against the design's budgets.
--
-- Run as `nvim --headless --clean -l bench/run.lua [root]`, where `root` is the checkout whose `lua/` is measured,
-- default this repository; the harness and the bench line always come from this one, so two checkouts are measured
-- the same way. `BENCH_FORMAT=tsv` prints one `scenario<TAB>median<TAB>p95` line per scenario instead of the report.
-- Exits non-zero when a median exceeds its budget. With `g:seamline_bench_no_main` set, loading it only returns the
-- module, for tests.

local here = vim.fn.fnamemodify(debug.getinfo(1, 'S').source:sub(2), ':p:h:h')
local root = vim.fn.fnamemodify(_G.arg and _G.arg[1] or here, ':p'):gsub('/$', '')
vim.opt.runtimepath:prepend(root)
package.path = here .. '/?.lua;' .. package.path

local bench_line = require 'bench.line'

local WARMUP = 2000
local SAMPLES = 20000

---@class seamline.bench.Scenario
---@field name string
---@field budget? number microseconds
---@field prepare? fun() run before each sample, outside the timing
---@field run fun()

local M = {}

local hrtime = vim.uv.hrtime

---The median and 95th percentile of `fn`'s duration in microseconds, each sample prepared by `prepare`.
function M.measure(fn, prepare)
    for _ = 1, WARMUP do
        if prepare then
            prepare()
        end
        fn()
    end
    local samples = {}
    for i = 1, SAMPLES do
        if prepare then
            prepare()
        end
        local t = hrtime()
        fn()
        samples[i] = (hrtime() - t) / 1000
    end
    table.sort(samples)
    return samples[math.ceil(#samples * 0.5)], samples[math.ceil(#samples * 0.95)]
end

---Sets the bench line up in the window and returns the scenarios.
---@return seamline.bench.Scenario[]
function M.scenarios()
    vim.o.columns, vim.o.laststatus = bench_line.COLUMNS, 3
    bench_line.setup()
    local seamline = require 'seamline'
    local layout = require 'seamline.layout'
    vim.g.statusline_winid = vim.api.nvim_get_current_win()
    local draw = seamline.draw
    draw()

    ---The arguments of the layout a full draw at `columns` solves.
    local function captured(columns)
        vim.o.columns = columns
        local solve, args = layout.solve, nil
        layout.solve = function(...)
            args = { ... }
            return solve(...)
        end
        bench_line.state.file = bench_line.state.file + 1
        seamline.invalidate 'file'
        draw()
        layout.solve = solve
        vim.o.columns = bench_line.COLUMNS
        draw()
        return assert(args, 'the draw did not lay out')
    end
    local wide, narrow = captured(bench_line.COLUMNS), captured(bench_line.NARROW)

    local state = bench_line.state
    return {
        { name = 'Memo hit', budget = 5, run = draw },
        {
            name = 'Slot splice',
            budget = 10,
            prepare = function()
                state.line = state.line + 1
                seamline.invalidate 'cursor'
            end,
            run = draw,
        },
        {
            name = 'Full draw',
            budget = 50,
            prepare = function()
                state.file = state.file + 1
                seamline.invalidate 'file'
            end,
            run = draw,
        },
        {
            name = 'Layout',
            run = function()
                layout.solve(wide[1], wide[2], wide[3])
            end,
        },
        {
            name = 'Narrow layout',
            run = function()
                layout.solve(narrow[1], narrow[2], narrow[3])
            end,
        },
    }
end

local function cpu_model()
    local f = io.open '/proc/cpuinfo'
    if f then
        for line in f:lines() do
            local model = line:match '^model name%s*:%s*(.+)$'
            if model then
                f:close()
                return model
            end
        end
        f:close()
    end
    local res = vim.system({ 'sysctl', '-n', 'machdep.cpu.brand_string' }, { text = true }):wait()
    return res.code == 0 and vim.trim(res.stdout) or 'unknown'
end

function M.main()
    local tsv = vim.env.BENCH_FORMAT == 'tsv'
    local out, failed = {}, false
    if not tsv then
        out[#out + 1] = '| Scenario | Median (µs) | p95 (µs) | Budget (µs) | Result |'
        out[#out + 1] = '|---|---:|---:|---:|---|'
    end
    for _, s in ipairs(M.scenarios()) do
        local median, p95 = M.measure(s.run, s.prepare)
        local ok = not s.budget or median <= s.budget
        failed = failed or not ok
        if tsv then
            out[#out + 1] = ('%s\t%.2f\t%.2f'):format(s.name, median, p95)
        else
            out[#out + 1] = ('| %s | %.2f | %.2f | %s | %s |'):format(
                s.name,
                median,
                p95,
                s.budget and tostring(s.budget) or '—',
                s.budget and (ok and 'pass' or '**fail**') or '—'
            )
        end
    end
    if not tsv then
        local v = vim.version()
        out[#out + 1] = ''
        out[#out + 1] = ('Neovim %d.%d.%d, %s, %s'):format(
            v.major,
            v.minor,
            v.patch,
            jit and jit.version or _VERSION,
            cpu_model()
        )
    end
    io.stdout:write(table.concat(out, '\n') .. '\n')
    -- os.exit does not flush stdout when it is a file.
    io.stdout:flush()
    return failed and 1 or 0
end

if not vim.g.seamline_bench_no_main then
    os.exit(M.main())
end

return M
