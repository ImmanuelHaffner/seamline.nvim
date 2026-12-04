-- Cache entries: one per segment and key, holding the value, its style and the memoised fitter.

local M = {}

---@class seamline.Entry
---@field segment string
---@field key any
---@field value any
---@field has_value boolean
---@field stale boolean
---@field version integer bumped whenever what the entry draws may change
---@field style? table the segment's base style, its `hl` evaluated when the value was stored
---@field fitter? seamline.Fitter built from the stored value, cleared on store

local entries = {} ---@type table<string, table<any, seamline.Entry>>

---The entry of `segment` under `key`, created empty on first use.
---@param segment string
---@param key any
---@return seamline.Entry
function M.get(segment, key)
    local by_key = entries[segment]
    if not by_key then
        by_key = {}
        entries[segment] = by_key
    end
    local entry = by_key[key]
    if not entry then
        entry = { segment = segment, key = key, has_value = false, stale = true, version = 0 }
        by_key[key] = entry
    end
    return entry
end

---Stores a value and the style evaluated from it; the entry becomes fresh.
---@param entry seamline.Entry
---@param value any
---@param style? table
function M.store(entry, value, style)
    entry.value, entry.has_value, entry.style = value, true, style
    entry.stale, entry.fitter = false, nil
    entry.version = entry.version + 1
end

---Marks a synchronous entry stale; its next draw recomputes it, so its version changes now.
---@param entry seamline.Entry
function M.mark_stale(entry)
    entry.stale = true
    entry.version = entry.version + 1
end

---Drops every entry.
function M.reset()
    entries = {}
end

return M
