-- How the buffer indents: with spaces or tabs, and how wide a level is. Narrow windows show a symbol instead of the
-- name.
return {
    on = { 'BufEnter', { 'OptionSet', pattern = { 'expandtab', 'shiftwidth', 'tabstop' } } },
    provider = function(ctx)
        local bo = vim.bo[ctx.buf]
        if bo.buftype ~= '' or not bo.modifiable then
            return nil
        end
        -- A shiftwidth of 0 follows tabstop.
        return { tabs = not bo.expandtab, width = bo.shiftwidth > 0 and bo.shiftwidth or bo.tabstop }
    end,
    render = function(indent)
        local name, symbol = 'Spaces', '␣'
        if indent.tabs then
            name, symbol = 'Tabs', '⇥'
        end
        return { variants = { (' %s: %d '):format(name, indent.width), (' %s%d '):format(symbol, indent.width) } }
    end,
    hl = { fg = '#d8dee9', bg = '#3b4252' },
    priority = 25,
}
