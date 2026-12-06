-- The host name when Neovim runs over SSH, so a remote session is never mistaken for a local one. Narrow windows show
-- only that the session is remote.
return {
    scope = 'global',
    on = {},
    provider = function()
        if not vim.env.SSH_CONNECTION then
            return nil
        end
        return vim.fn.hostname()
    end,
    render = function(host)
        return { variants = { ' ssh ' .. host .. ' ', ' ssh ' } }
    end,
    hl = { fg = '#2e3440', bg = '#bf616a', bold = true },
    priority = 85,
}
