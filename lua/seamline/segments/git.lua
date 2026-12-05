-- The branch of the repository a window's directory lies in, or its detached HEAD, read asynchronously with `git`.

local util = require 'seamline.segments.util'

local M = {}

M.ICON = '\u{e0a0}'

---Runs `cmd` in `cwd`, calling `on_exit(result)` from a fast context; returns the process, or nil and the error when
---it cannot start, such as when `git` is missing.
local function spawn(cmd, cwd, on_exit)
    local ok, proc = pcall(vim.system, cmd, { cwd = cwd, text = true }, on_exit)
    if not ok then
        return nil, proc
    end
    return proc
end

---The git segment. Factory option `icon`, default the powerline branch glyph; any other field overrides the
---segment's. The value is the branch name, `HEAD detached at <sha>`, or nil outside a repository, which hides the
---segment without counting as a failure.
---@param opts? table
---@return table
function M.new(opts)
    local own, rest = util.split(opts, { 'icon' })
    local icon = own.icon or M.ICON
    return util.merge({
        scope = 'win',
        key = function(ctx)
            return ctx.cwd
        end,
        async = true,
        on = { 'DirChanged', 'FocusGained', 'BufWritePost', { 'User', pattern = 'GitHead' } },
        throttle = 5000,
        provider = function(ctx, done)
            if vim.fn.isdirectory(ctx.cwd) == 0 then
                done(nil)
                return
            end
            local current
            local function fail(err)
                done(nil, err)
            end
            local function detached(r)
                if r.code ~= 0 then
                    -- Outside a repository, or in one without commits.
                    done(nil)
                else
                    done('HEAD detached at ' .. vim.trim(r.stdout))
                end
            end
            local err
            current, err = spawn({ 'git', 'symbolic-ref', '--short', '-q', 'HEAD' }, ctx.cwd, function(r)
                if r.code == 0 then
                    done(vim.trim(r.stdout))
                    return
                end
                vim.schedule(function()
                    local e
                    current, e = spawn({ 'git', 'rev-parse', '--short', 'HEAD' }, ctx.cwd, detached)
                    if not current then
                        fail(e)
                    end
                end)
            end)
            if not current then
                fail(err)
                return
            end
            return {
                kill = function()
                    if current then
                        current:kill(15)
                    end
                end,
            }
        end,
        render = function(head)
            return { variants = { ' ' .. icon .. ' ' .. head .. ' ', ' ' .. icon .. ' ' } }
        end,
        priority = 20,
    }, rest)
end

return M
