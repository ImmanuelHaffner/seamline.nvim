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
---@field displayed? integer when a keyed entry was last displayed, for eviction
---@field run? seamline.Run the state of an async entry's runs
---@field shown? table<integer, any> the scope key under which each display record holds an async entry
---@field views? table<seamline.LineEntry, table> what each line entry draws of the entry, kept by `seamline.compose`

---Entries under a custom `key` belong to no window or buffer, so each segment keeps at most this many.
M.KEYED_LIMIT = 64

local entries = {} ---@type table<string, table<any, seamline.Entry>>
local keyed_counts = {} ---@type table<string, integer>
local display_clock = 0

local function noop(_) end
local on_drop = noop ---@type fun(entry: seamline.Entry)

---Sets the function called with every entry dropped or evicted, so its run can be cancelled; it may be called
---during a draw. `nil` restores none.
---@param fn? fun(entry: seamline.Entry)
function M.set_on_drop(fn)
    on_drop = fn or noop
end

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

---The entry of a keyed segment under the key derived for this draw, marked as just displayed. A new key beyond
---`M.KEYED_LIMIT` evicts the entry displayed least recently.
---@param segment string
---@param key string|number
---@return seamline.Entry
function M.get_keyed(segment, key)
    local by_key = entries[segment]
    local is_new = not (by_key and by_key[key])
    local entry = M.get(segment, key)
    display_clock = display_clock + 1
    entry.displayed = display_clock
    if is_new then
        local count = (keyed_counts[segment] or 0) + 1
        if count > M.KEYED_LIMIT then
            local oldest
            for _, e in pairs(entries[segment]) do
                if not oldest or e.displayed < oldest.displayed then
                    oldest = e
                end
            end
            entries[segment][oldest.key] = nil
            on_drop(oldest)
            count = count - 1
        end
        keyed_counts[segment] = count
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

---Marks an entry stale. A synchronous entry's version changes now, since its next draw recomputes it; an async
---entry keeps drawing its value until a run stores a new one, so its version stays.
---@param entry seamline.Entry
---@param async? boolean
function M.mark_stale(entry, async)
    entry.stale = true
    if not async then
        entry.version = entry.version + 1
    end
end

---The entries of `segment` by key; the table is the cache's own, so do not modify it.
---@param segment string
---@return table<any, seamline.Entry>
function M.entries(segment)
    return entries[segment] or {}
end

---Drops the entry of `segment` under `key`, if any.
---@param segment string
---@param key any
function M.drop(segment, key)
    local by_key = entries[segment]
    local entry = by_key and by_key[key]
    if entry then
        by_key[key] = nil
        on_drop(entry)
    end
end

---Drops every entry.
function M.reset()
    entries, keyed_counts = {}, {}
end

return M
