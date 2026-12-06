-- The buffer's filetype, with its icon and colour from nvim-web-devicons when that plugin is installed. Narrow
-- windows show only the icon.
--
-- The plugin is required once, here, rather than in the provider, because loading a module reads files and the
-- provider runs while the statusline is drawn. `get_icon_color_by_filetype(ft)` returns the icon and its colour
-- (checked against nvim-web-devicons @ 2026-09-21, 58447c1).
local ok, devicons = pcall(require, 'nvim-web-devicons')

return {
    on = { 'BufEnter', 'FileType' },
    provider = function(ctx)
        if ctx.filetype == '' then
            return nil
        end
        local icon, color
        if ok then
            icon, color = devicons.get_icon_color_by_filetype(ctx.filetype, { default = true })
        end
        return { filetype = ctx.filetype, icon = icon, color = color }
    end,
    render = function(ft)
        if not ft.icon then
            return ' ' .. ft.filetype .. ' '
        end
        local icon = { ft.icon, fg = ft.color }
        return { variants = { { ' ', icon, ' ' .. ft.filetype .. ' ' }, { ' ', icon, ' ' } } }
    end,
    hl = { fg = '#d8dee9', bg = '#434c5e' },
    priority = 35,
}
