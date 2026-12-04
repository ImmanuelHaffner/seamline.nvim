-- Spans of the last full draw of each statusline, so tests can check every transition against its neighbours.

local M = {}

---@class seamline.Spans columns are 0-based display cells
---@field fill? string the line's fill colour
---@field budget integer
---@field total integer cells of segments and transitions
---@field segments { name: string, start: integer, width: integer }[]
---@field transitions seamline.TransitionSpan[]

---@class seamline.TransitionSpan
---@field start integer
---@field owner 'left'|'right'
---@field left? integer index into `segments`; nil: the fill
---@field right? integer
---@field inks ('left'|'right'|'fg')[]

local last = {} ---@type table<integer, seamline.Spans>

---@param win integer
---@param spans? seamline.Spans nil: the window drew no line
function M.record(win, spans)
    last[win] = spans
end

---The spans of the latest full draw of window `win`'s statusline.
---@param win integer
---@return seamline.Spans?
function M.last(win)
    return last[win]
end

function M.reset()
    last = {}
end

return M
