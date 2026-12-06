-- Flags for the window options that change how text is shown: spell checking with its languages, soft wrapping and
-- 'list'. Hidden when none is set; narrow windows show one letter per flag.
return {
    scope = 'win',
    on = { 'BufWinEnter', 'WinEnter', { 'OptionSet', pattern = { 'spell', 'spelllang', 'wrap', 'list' } } },
    provider = function(ctx)
        local wo = vim.wo[ctx.win]
        local flags = {}
        if wo.spell then
            local lang = vim.bo[vim.api.nvim_win_get_buf(ctx.win)].spelllang
            flags[#flags + 1] = { long = 'spell:' .. lang, short = 'S' }
        end
        if wo.wrap then
            flags[#flags + 1] = { long = 'wrap', short = 'W' }
        end
        if wo.list then
            flags[#flags + 1] = { long = 'list', short = 'L' }
        end
        return #flags > 0 and flags or nil
    end,
    render = function(flags)
        local long, short = {}, {}
        for i, f in ipairs(flags) do
            long[i], short[i] = f.long, f.short
        end
        return { variants = { ' ' .. table.concat(long, ' ') .. ' ', ' ' .. table.concat(short) .. ' ' } }
    end,
    hl = { fg = '#b48ead', bg = '#3b4252' },
    priority = 15,
}
