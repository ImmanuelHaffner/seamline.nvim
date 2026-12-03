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

return H
