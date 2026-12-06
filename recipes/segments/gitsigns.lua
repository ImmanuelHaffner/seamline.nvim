-- Lines added, changed and removed in the buffer, as gitsigns.nvim counts them. Hidden without changes and without
-- gitsigns; narrow windows show the total.
--
-- gitsigns stores the counts in `b:gitsigns_status_dict` (`added`, `changed`, `removed`) and fires `User
-- GitSignsUpdate` with the buffer in `data.buffer` whenever they change (checked against gitsigns.nvim @ 2026-09-22,
-- 070a5d7), so only that buffer's entry is refreshed.
local function add(chunks, n, label, fg)
    if n > 0 then
        chunks[#chunks + 1] = { (' %s%d'):format(label, n), fg = fg }
    end
end

return {
    on = {
        'BufEnter',
        {
            'User',
            pattern = 'GitSignsUpdate',
            target = function(args)
                return args.data and args.data.buffer
            end,
        },
    },
    provider = function(ctx)
        local s = vim.b[ctx.buf].gitsigns_status_dict
        if not s then
            return nil
        end
        local d = { added = s.added or 0, changed = s.changed or 0, removed = s.removed or 0 }
        return (d.added + d.changed + d.removed) > 0 and d or nil
    end,
    render = function(d)
        local full = {}
        add(full, d.added, '+', '#a3be8c')
        add(full, d.changed, '~', '#ebcb8b')
        add(full, d.removed, '-', '#bf616a')
        full[#full + 1] = ' '
        return { variants = { full, (' ±%d '):format(d.added + d.changed + d.removed) } }
    end,
    hl = { fg = '#d8dee9', bg = '#3b4252' },
    priority = 35,
}
