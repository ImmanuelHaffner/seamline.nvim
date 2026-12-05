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
    local noname = own.noname or '[No Name]'
    local last_path, last_forms
    local function forms(path)
        if path ~= last_path then
            last_path, last_forms = path, path == '' and { noname } or util.path_forms(path)
        end
        return last_forms
    end
    return util.merge({
        scope = 'buf',
        on = { 'BufEnter', 'BufFilePost', 'BufModifiedSet', { 'OptionSet', pattern = { 'readonly', 'modifiable' } } },
        provider = function(ctx)
            local bo = vim.bo[ctx.buf]
            return { path = ctx.name, modified = bo.modified, readonly = bo.readonly or not bo.modifiable }
        end,
        fit = function(file, _, width)
            local marks = (file.modified and modified or '') .. (file.readonly and readonly or '')
            local room = width - 2 - vim.api.nvim_strwidth(marks)
            return ' ' .. util.widest(forms(file.path), room) .. marks .. ' '
        end,
    }, rest)
end

return M
