-- Counts of the working tree's staged, modified and untracked files, read with `git status` asynchronously and shared
-- by every window in one directory. Hidden outside a repository and in a clean one; narrow windows show the total.
local function add(chunks, n, label, fg)
    if n > 0 then
        chunks[#chunks + 1] = { (' %s%d'):format(label, n), fg = fg }
    end
end

return {
    scope = 'win',
    key = function(ctx)
        return ctx.cwd
    end,
    async = true,
    on = { 'DirChanged', 'FocusGained', 'BufWritePost', { 'User', pattern = 'FugitiveChanged' } },
    throttle = 2000,
    provider = function(ctx, done)
        if vim.fn.isdirectory(ctx.cwd) == 0 then
            return done(nil)
        end
        -- --no-optional-locks keeps the status from contending with git commands the user runs meanwhile.
        local cmd = { 'git', '--no-optional-locks', 'status', '--porcelain' }
        return vim.system(cmd, { cwd = ctx.cwd, text = true }, function(r)
            if r.code ~= 0 then
                return done(nil)
            end
            local s = { staged = 0, modified = 0, untracked = 0 }
            for line in r.stdout:gmatch '[^\n]+' do
                local x, y = line:sub(1, 1), line:sub(2, 2)
                if x == '?' then
                    s.untracked = s.untracked + 1
                else
                    s.staged = s.staged + (x ~= ' ' and 1 or 0)
                    s.modified = s.modified + (y ~= ' ' and 1 or 0)
                end
            end
            done((s.staged + s.modified + s.untracked) > 0 and s or nil)
        end)
    end,
    render = function(s)
        local full = {}
        add(full, s.staged, '+', '#a3be8c')
        add(full, s.modified, '~', '#ebcb8b')
        add(full, s.untracked, '?', '#81a1c1')
        full[#full + 1] = ' '
        return { variants = { full, (' ±%d '):format(s.staged + s.modified + s.untracked) } }
    end,
    hl = { fg = '#d8dee9', bg = '#434c5e' },
    priority = 25,
}
