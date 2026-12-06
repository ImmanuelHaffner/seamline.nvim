-- The file's encoding and line endings, shown only where they differ from UTF-8 and the platform's own line endings,
-- so the segment takes space only when something is unusual.
return {
    on = { 'BufEnter', 'BufWritePost', { 'OptionSet', pattern = { 'fileencoding', 'fileformat', 'bomb' } } },
    provider = function(ctx)
        local bo = vim.bo[ctx.buf]
        if bo.buftype ~= '' then
            return nil
        end
        local parts = {}
        local enc = bo.fileencoding ~= '' and bo.fileencoding or vim.o.encoding
        if enc ~= 'utf-8' or bo.bomb then
            parts[#parts + 1] = enc .. (bo.bomb and ' BOM' or '')
        end
        if bo.fileformat ~= vim.split(vim.o.fileformats, ',')[1] then
            parts[#parts + 1] = bo.fileformat
        end
        return #parts > 0 and table.concat(parts, ' · ') or nil
    end,
    render = function(text)
        return ' ' .. text .. ' '
    end,
    hl = { fg = '#ebcb8b', bg = '#434c5e' },
    priority = 30,
}
