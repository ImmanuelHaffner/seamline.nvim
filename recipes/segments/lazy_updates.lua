-- The number of plugin updates lazy.nvim's checker found. Hidden without updates, and without lazy.nvim or its
-- checker.
--
-- `require('lazy.status').updates()` returns lazy's plugin icon followed by the count, or false, and lazy fires `User
-- LazyCheck` after each check (checked against lazy.nvim @ 2025-12-17, 306a055). The provider reads the count only
-- once the checker has run, since calling into it earlier would load modules while the statusline is drawn.
return {
    scope = 'global',
    on = { { 'User', pattern = { 'LazyCheck', 'LazyUpdate', 'LazySync' } } },
    provider = function()
        if not package.loaded['lazy.manage.checker'] then
            return nil
        end
        local updates = require('lazy.status').updates()
        return updates and tonumber(updates:match '%d+$') or nil
    end,
    render = function(n)
        return { variants = { (' ⇡%d updates '):format(n), (' ⇡%d '):format(n) } }
    end,
    hl = { fg = '#2e3440', bg = '#ebcb8b' },
    priority = 10,
}
