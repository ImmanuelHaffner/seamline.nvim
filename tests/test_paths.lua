local H = require 'tests.helpers'

local eq = MiniTest.expect.equality

local T = H.new_set { 'Core segments', 'Segment specification/Fixed, variant and adaptive segments' }

local util = require 'seamline.segments.util'

local function random_path(rng)
    local parts = {}
    local root = rng.pick { '/', vim.env.HOME .. '/', '' }
    for i = 1, rng.int(1, 7) do
        local len = rng.int(1, 12)
        local name = (rng.int(1, 4) == 1 and '.' or '') .. ('abcdefghijkl'):sub(1, len) .. i
        parts[#parts + 1] = name
    end
    return root .. table.concat(parts, '/')
end

T['property: cwd shortening is monotone'] = function()
    local S = require 'seamline.segments'
    H.property(300, function(rng)
        local fit = S.cwd().fit
        local path = random_path(rng)
        local last = vim.fs.basename(path)
        local natural = vim.api.nvim_strwidth(fit(path, {}, 2147483647))
        local previous = -1
        for width = 0, natural + 2 do
            local content = fit(path, {}, width)
            local w = vim.api.nvim_strwidth(content)
            if w < previous then
                error(
                    ('%s: width %d gives %d cells, narrower than %d at width %d'):format(
                        path,
                        width,
                        w,
                        previous,
                        width - 1
                    )
                )
            end
            if w > width and content ~= fit(path, {}, 0) then
                error(('%s: width %d gives %q, wider than asked though not the narrowest'):format(path, width, content))
            end
            if not content:find(last, 1, true) then
                error(('%s: %q lost the last component'):format(path, content))
            end
            previous = w
        end
    end)
end

T['path forms are strictly narrowing'] = function()
    local forms = util.path_forms '/usr/local/share/nvim'
    eq(vim.list_slice(forms), {
        '/usr/local/share/nvim',
        '/u/local/share/nvim',
        '/u/l/share/nvim',
        '/u/l/s/nvim',
        '…/l/s/nvim',
        '…/s/nvim',
        '…/nvim',
    })
    eq(forms.widths, { 21, 19, 15, 11, 10, 8, 6 })
end

T['the root and home are their own only form'] = function()
    eq({ vim.list_slice(util.path_forms '/'), vim.list_slice(util.path_forms(vim.env.HOME)) }, { { '/' }, { '~' } })
end

T['merging options replaces lists whole'] = function()
    eq(
        util.merge({ on = { 'A', 'B' }, x = { y = 1, z = 2 } }, { on = { 'C' }, x = { z = 3 } }),
        { on = { 'C' }, x = { y = 1, z = 3 } }
    )
end

return T
