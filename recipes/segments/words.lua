-- The number of words in prose buffers. Throttled, so a buffer that becomes prose is counted at once, while typing
-- recounts at most twice a second.
local PROSE = { markdown = true, text = true, tex = true, rst = true, asciidoc = true, gitcommit = true }

return {
    on = { 'BufEnter', 'TextChanged', 'TextChangedI', 'FileType' },
    throttle = 500,
    provider = function(ctx)
        if not PROSE[ctx.filetype] then
            return nil
        end
        -- Counted from the lines rather than with wordcount(), which reads only the current buffer.
        local n = 0
        for _, line in ipairs(vim.api.nvim_buf_get_lines(ctx.buf, 0, -1, false)) do
            n = n + select(2, line:gsub('%S+', ''))
        end
        return n
    end,
    render = function(n)
        return { variants = { { { ' ' .. n, bold = true }, ' words ' }, (' %dw '):format(n) } }
    end,
    hl = { fg = '#a3be8c', bg = '#3b4252' },
    priority = 20,
}
