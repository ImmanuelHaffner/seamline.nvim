-- How far through the buffer the cursor is, as a bar that fills from the top line to the last.
local BLOCKS = { '▁', '▂', '▃', '▄', '▅', '▆', '▇', '█' }

return {
    scope = 'win',
    on = { 'CursorMoved', 'CursorMovedI', 'BufWinEnter', 'TextChanged', 'TextChangedI' },
    provider = function(ctx)
        local line = vim.api.nvim_win_get_cursor(ctx.win)[1]
        local total = vim.api.nvim_buf_line_count(vim.api.nvim_win_get_buf(ctx.win))
        if total <= 1 then
            return #BLOCKS
        end
        return math.floor((line - 1) / (total - 1) * (#BLOCKS - 1) + 0.5) + 1
    end,
    render = function(i)
        return ' ' .. BLOCKS[i]:rep(2) .. ' '
    end,
    hl = { fg = '#88c0d0', bg = '#434c5e' },
    priority = 15,
}
