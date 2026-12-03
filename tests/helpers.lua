local H = {}

H.root = vim.fn.fnamemodify(debug.getinfo(1, 'S').source:sub(2), ':p:h:h')

---Creates a test set declaring the `docs/design.md` sections it covers, as heading paths such as
---`'Layout/Priorities'`.
---@param covers string[]
---@param opts? table options of `MiniTest.new_set`
function H.new_set(covers, opts)
    opts = opts or {}
    opts.data = vim.tbl_extend('force', opts.data or {}, { covers = covers })
    return MiniTest.new_set(opts)
end

---Creates a child Neovim; `H.child_hooks` restarts it before every case.
function H.new_child()
    return MiniTest.new_child_neovim()
end

---Hooks giving every case a fresh child, started with `--clean`, `tests/child_init.lua` and 80×24.
function H.child_hooks(child)
    return {
        pre_case = function()
            child.restart { '-u', H.root .. '/tests/child_init.lua' }
        end,
        post_once = child.stop,
    }
end

---Returns the entries of a 'runtimepath' value that lie under none of `roots`, comparing resolved paths.
---@param rtp string
---@param roots string[]
---@return string[]
function H.outside(rtp, roots)
    local resolved = vim.tbl_map(function(root)
        return vim.fs.normalize(vim.fn.resolve(root))
    end, roots)
    return vim.tbl_filter(function(entry)
        local path = vim.fs.normalize(vim.fn.resolve(entry))
        for _, root in ipairs(resolved) do
            if path == root or vim.startswith(path, root .. '/') then
                return false
            end
        end
        return true
    end, vim.split(rtp, ',', { trimempty = true }))
end

---Expects `str` to contain `sub` literally, printing `str` on failure.
H.expect_contains = MiniTest.new_expectation('string containing a substring', function(str, sub)
    return str:find(sub, 1, true) ~= nil
end, function(str, sub)
    return ('Substring: %s\nString:\n%s'):format(sub, str)
end)

---A deterministic random generator (Park–Miller), identical on every platform and Lua implementation.
---Seeded from `seed`, else from `$SEED`, else 1.
---@param seed? integer
function H.rng(seed)
    seed = seed or tonumber(vim.env.SEED) or 1
    local state = seed % 2147483646 + 1
    local rng = { seed = seed }
    ---A random integer in [a, b].
    function rng.int(a, b)
        state = state * 48271 % 2147483647
        return a + state % (b - a + 1)
    end
    function rng.pick(list)
        return list[rng.int(1, #list)]
    end
    return rng
end

---Runs `check(rng, i)` for `n` generated cases from one generator; a failure names the case and the seed that
---reproduces it.
---@param n integer
---@param check fun(rng: table, i: integer)
function H.property(n, check)
    local rng = H.rng()
    for i = 1, n do
        local ok, err = pcall(check, rng, i)
        if not ok then
            error(('%s\n(generated case %d of %d; reproduce with SEED=%d)'):format(err, i, n, rng.seed), 0)
        end
    end
end

---A layout `fit` over fixed widths, widest first: the widest no wider than the target, else the narrowest.
---@param list integer[]
function H.forms(list)
    return function(width)
        for _, w in ipairs(list) do
            if w <= width then
                return w
            end
        end
        return list[#list]
    end
end

---Generates a line of layout items in line order, with random groups, widths, forms, levels and backgrounds,
---and a boundary function whose costs depend on whether neighbouring backgrounds differ. Each item lists the
---widths it can take in `allowed`, widest first.
---@return { items: seamline.LayoutItem[], boundary_width: seamline.BoundaryWidth }
function H.random_line(rng)
    local layout = require 'seamline.layout'
    local levels = { 0, 10, 20, 30, 40, 50, 60, 70, 80, 90, 100 }
    local items = {}
    for _, group in ipairs { 'left', 'center', 'right' } do
        for _ = 1, rng.int(0, 4) do
            local natural = rng.int(1, 30)
            local widths = { natural }
            local form = rng.int(1, 3)
            if form == 2 then -- variants
                for _ = 1, rng.int(1, 3) do
                    widths[#widths + 1] = rng.int(1, natural)
                end
            elseif form == 3 then -- adaptive, in steps down to a minimum
                local minimum, step = rng.int(1, natural), rng.int(1, 3)
                for w = natural - step, minimum + 1, -step do
                    widths[#widths + 1] = w
                end
                widths[#widths + 1] = minimum
            end
            table.sort(widths, function(a, b)
                return a > b
            end)
            local allowed = {}
            for _, w in ipairs(widths) do
                if w ~= allowed[#allowed] then
                    allowed[#allowed + 1] = w
                end
            end
            local p = rng.int(1, #levels)
            items[#items + 1] = {
                id = #items + 1,
                group = group,
                natural = allowed[1],
                minimum = allowed[#allowed],
                allowed = allowed,
                fit = H.forms(allowed),
                shrink = levels[rng.int(1, p)],
                priority = levels[p],
                bg = rng.int(1, 3),
            }
        end
    end
    local same, differ, edges = rng.int(0, 1), rng.int(1, 2), rng.int(0, 1) == 1
    local function boundary_width(a, b)
        if a == layout.EDGE or b == layout.EDGE then
            local other = a == layout.EDGE and b or a
            return (edges and other ~= layout.FILL) and differ or 0
        end
        local bg_a = a == layout.FILL and 0 or a.bg
        local bg_b = b == layout.FILL and 0 or b.bg
        return bg_a == bg_b and same or differ
    end
    return { items = items, boundary_width = boundary_width }
end

return H
