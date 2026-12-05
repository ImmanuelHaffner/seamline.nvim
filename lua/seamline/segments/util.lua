-- Helpers shared by the core segments: merging options over defaults, and shortening paths and text to a width.

local M = {}

local function is_list(t)
    return type(t) == 'table' and (next(t) == nil or vim.islist(t))
end

---Merges `opts` over `defaults`, recursing into tables that are not lists; a list, such as `on`, is replaced whole,
---so a caller's triggers never mix with the defaults by index.
---@param defaults table
---@param opts? table
---@return table
function M.merge(defaults, opts)
    local out = {}
    for k, v in pairs(defaults) do
        out[k] = v
    end
    for k, v in pairs(opts or {}) do
        local d = out[k]
        if type(v) == 'table' and type(d) == 'table' and not is_list(v) and not is_list(d) then
            out[k] = M.merge(d, v)
        else
            out[k] = v
        end
    end
    return out
end

---Removes the factory options `names` from `opts`, returning them and the remaining segment fields.
---@param opts? table
---@param names string[]
---@return table own
---@return table rest
function M.split(opts, names)
    local own, rest = {}, {}
    for k, v in pairs(opts or {}) do
        if vim.list_contains(names, k) then
            own[k] = v
        else
            rest[k] = v
        end
    end
    return own, rest
end

---The forms a path can be shown in, widest first and each strictly narrower than the one before: `$HOME` as `~`,
---then folders abbreviated to their first character from the root on, then leading folders dropped behind `…`.
---The last component is always kept whole.
---@param path string
---@return string[]
function M.path_forms(path)
    path = vim.fn.fnamemodify(path, ':~')
    if path == '/' or path == '~' or path == '' then
        return { path }
    end
    local parts = vim.split(path, '/', { plain = true })
    local candidates = { path }
    local abbr = vim.list_slice(parts)
    for i = 1, #parts - 1 do
        local p = parts[i]
        if p ~= '' and p ~= '~' then
            -- Hidden folders keep their dot and one character, so `.config` reads as `.c`.
            abbr[i] = vim.fn.strcharpart(p, 0, p:sub(1, 1) == '.' and 2 or 1)
            candidates[#candidates + 1] = table.concat(abbr, '/')
        end
    end
    -- An absolute path's first part is the empty root, which dropping alone would not narrow.
    for i = parts[1] == '' and 3 or 2, #abbr do
        candidates[#candidates + 1] = '…/' .. table.concat(abbr, '/', i)
    end
    local forms, last = {}, math.huge
    for _, c in ipairs(candidates) do
        local w = vim.api.nvim_strwidth(c)
        if w < last then
            forms[#forms + 1], last = c, w
        end
    end
    return forms
end

---The widest of `forms`, listed widest first, that fits `width` cells, else the narrowest.
---@param forms string[]
---@param width integer
---@return string
function M.widest(forms, width)
    for _, f in ipairs(forms) do
        if vim.api.nvim_strwidth(f) <= width then
            return f
        end
    end
    return forms[#forms]
end

---`text` cut to at most `width` cells, ending in `…` when cut; empty when `width` is below one cell.
---@param text string
---@param width integer
---@return string
function M.truncate(text, width)
    if vim.api.nvim_strwidth(text) <= width then
        return text
    end
    if width < 1 then
        return ''
    end
    local n = vim.fn.strchars(text)
    local out = ''
    for i = 1, n do
        local candidate = vim.fn.strcharpart(text, 0, i)
        if vim.api.nvim_strwidth(candidate) + 1 > width then
            break
        end
        out = candidate
    end
    return out .. '…'
end

return M
