-- Checks that every section of the design has a test and that every section a test declares exists.
--
-- Run as `nvim -l scripts/check_design_coverage.lua [design tests pattern]`, from the repository root. Without
-- arguments it checks `docs/design.md` against `tests/**/test_*.lua`, leaving out the sections still pending; with
-- them, it checks the given design against the files matching `pattern` under `tests`, strictly. Test sets declare
-- the sections they cover as heading paths, `Parent/Child`, in `data.covers`; the check collects every case with
-- mini.test and compares the declarations with the headings.

local root = vim.fn.getcwd()
local design_path = arg[1] or 'docs/design.md'
local tests_dir = arg[2] or 'tests'
local pattern = arg[3] or 'test_*.lua'

-- Sections that state no testable behaviour.
local EXEMPT = {
    ['Goals'] = true,
    ['Modules'] = true,
    ['Implementation order'] = true,
    ['Documentation and releases'] = true,
    ['Settled questions'] = true,
}

-- Sections whose implementation has not landed yet; the list shrinks to nothing as it does.
local PENDING = {
    ['Core segments'] = true,
    ['Testing and performance'] = true,
}
if arg[1] then
    -- A design given explicitly is checked strictly.
    PENDING = {}
end

---The heading paths of a Markdown file: level-two headings by title, level-three ones as `Parent/Child`.
local function headings(path)
    local list, parent = {}, nil
    local fence = false
    for line in io.lines(path) do
        if line:match '^```' then
            fence = not fence
        elseif not fence then
            local h2 = line:match '^## (.+)$'
            local h3 = line:match '^### (.+)$'
            if h2 then
                parent = h2
                list[#list + 1] = h2
            elseif h3 and parent then
                list[#list + 1] = parent .. '/' .. h3
            end
        end
    end
    return list
end

vim.opt.runtimepath:prepend(root)
vim.opt.runtimepath:append(root .. '/deps/mini.test')
package.path = root .. '/?.lua;' .. package.path
_G.MiniTest = require 'mini.test'
MiniTest.setup()

local files = vim.fn.globpath(tests_dir, '**/' .. pattern, false, true)
table.sort(files)
local cases = MiniTest.collect {
    find_files = function()
        return files
    end,
}

local declared = {} ---@type table<string, string[]> section -> files declaring it
for _, case in ipairs(cases) do
    for _, section in ipairs((case.data or {}).covers or {}) do
        local by = declared[section] or {}
        declared[section] = by
        if not vim.list_contains(by, case.desc[1]) then
            by[#by + 1] = case.desc[1]
        end
    end
end

local exists, uncovered, stale = {}, {}, {}
for _, path in ipairs(headings(design_path)) do
    exists[path] = true
    local top = path:match '^[^/]+'
    if not (EXEMPT[path] or EXEMPT[top] or PENDING[path] or PENDING[top]) and not declared[path] then
        uncovered[#uncovered + 1] = path
    end
end
for section, by in pairs(declared) do
    if not exists[section] then
        stale[#stale + 1] = ('%s (declared in %s)'):format(section, table.concat(by, ', '))
    end
end
table.sort(stale)

local out = io.stdout
if #uncovered > 0 then
    out:write 'Sections without a test:\n'
    for _, s in ipairs(uncovered) do
        out:write('  ' .. s .. '\n')
    end
end
if #stale > 0 then
    out:write 'Declared sections that do not exist:\n'
    for _, s in ipairs(stale) do
        out:write('  ' .. s .. '\n')
    end
end
if #uncovered + #stale > 0 then
    os.exit(1)
end
out:write(('All %d sections of %s are covered.\n'):format(vim.tbl_count(exists), design_path))
os.exit(0)
