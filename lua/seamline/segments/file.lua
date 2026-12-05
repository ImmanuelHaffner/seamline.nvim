-- The buffer's file name, as much of its path as fits, with markers for modified and read-only buffers.

local util = require 'seamline.segments.util'

local M = {}

---The file segment. Factory options: `modified` and `readonly`, the markers, default ` [+]` and ` [RO]`, and
---`noname`, shown for a buffer without a name, default `[No Name]`; any other field overrides the segment's.
---@param opts? table
---@return table
function M.new(opts)
    local own, rest = util.split(opts, { 'modified', 'readonly', 'noname' })
    local modified, readonly = own.modified or ' [+]', own.readonly or ' [RO]'
    local unnamed = { own.noname or '[No Name]' }
    local marks_width = {}
    return util.merge({
        scope = 'buf',
        on = { 'BufEnter', 'BufFilePost', 'BufModifiedSet', { 'OptionSet', pattern = { 'readonly', 'modifiable' } } },
        provider = function(ctx)
            local bo = vim.bo[ctx.buf]
            return { path = ctx.name, modified = bo.modified, readonly = bo.readonly or not bo.modifiable }
        end,
        fit = function(file, _, width)
            local marks = (file.modified and modified or '') .. (file.readonly and readonly or '')
            local mw = marks_width[marks]
            if not mw then
                mw = vim.api.nvim_strwidth(marks)
                marks_width[marks] = mw
            end
            local forms = file.path == '' and unnamed or util.path_forms(file.path)
            return ' ' .. util.widest(forms, width - 2 - mw) .. marks .. ' '
        end,
    }, rest)
end

return M
