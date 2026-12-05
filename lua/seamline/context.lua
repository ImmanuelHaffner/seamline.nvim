-- Draw contexts, scope contexts and scope keys, always built from live editor state.

local M = {}

---@class seamline.DrawCtx
---@field win integer
---@field buf integer
---@field tab integer
---@field cwd string the window's working directory, honouring `:lcd` and `:tcd`
---@field filetype string
---@field buftype string
---@field active boolean whether the window is the current one
---@field budget integer cells the statusline has: `columns` under `laststatus=3`, else the window's width

local api = vim.api

local function tabnr(tab)
    return api.nvim_tabpage_get_number(tab)
end

local BUF_OPT, GLOBAL_OPT = { buf = 0 }, {}

local function buf_option(name, buf)
    BUF_OPT.buf = buf
    return api.nvim_get_option_value(name, BUF_OPT)
end

---The window whose statusline Neovim is drawing, from `g:statusline_winid`, else the current window.
local function drawn_win()
    local ok, win = pcall(api.nvim_get_var, 'statusline_winid')
    if ok and win ~= 0 and api.nvim_win_is_valid(win) then
        return win
    end
    return api.nvim_get_current_win()
end

---Whether `laststatus=3`, where one statusline spans the whole screen.
---@return boolean
function M.global_statusline()
    return api.nvim_get_option_value('laststatus', GLOBAL_OPT) == 3
end

-- The window's working directory is the one field that costs a Vimscript call, and many draws never read it, so it
-- is looked up on first access; the draw context is built anew for every draw, so it is still live.
local LAZY = {
    __index = function(d, k)
        if k == 'cwd' then
            local cwd = vim.fn.getcwd(d.win, tabnr(d.tab))
            rawset(d, 'cwd', cwd)
            return cwd
        end
    end,
}

---The context of the statusline Neovim is drawing, or of window `win`.
---@param win? integer default `g:statusline_winid`, else the current window
---@param global? boolean whether `laststatus=3`; default read now
---@return seamline.DrawCtx
function M.draw_ctx(win, global)
    if not win or not api.nvim_win_is_valid(win) then
        win = drawn_win()
    end
    if global == nil then
        global = M.global_statusline()
    end
    local buf = api.nvim_win_get_buf(win)
    return setmetatable({
        win = win,
        buf = buf,
        tab = api.nvim_win_get_tabpage(win),
        filetype = buf_option('filetype', buf),
        buftype = buf_option('buftype', buf),
        active = win == api.nvim_get_current_win(),
        budget = global and api.nvim_get_option_value('columns', GLOBAL_OPT) or api.nvim_win_get_width(win),
    }, LAZY)
end

---A fresh scope context holding only what a value of that scope may depend on.
---@param scope 'global'|'tab'|'win'|'buf'
---@param d seamline.DrawCtx
---@return table
function M.scope_ctx(scope, d)
    if scope == 'global' then
        return { cwd = vim.fn.getcwd(-1, -1) }
    elseif scope == 'tab' then
        return { tab = d.tab, cwd = vim.fn.getcwd(-1, tabnr(d.tab)) }
    elseif scope == 'win' then
        return { win = d.win, tab = d.tab, cwd = d.cwd }
    end
    return { buf = d.buf, name = vim.api.nvim_buf_get_name(d.buf), filetype = d.filetype, buftype = d.buftype }
end

---A scope context built from live editor state for the scope key `key`, as a run or a click needs it outside any
---draw; nil when the window, buffer or tab no longer exists.
---@param scope 'global'|'tab'|'win'|'buf'
---@param key any an integer ID, or `true` for global
---@return table?
function M.live_scope_ctx(scope, key)
    if scope == 'global' then
        return { cwd = vim.fn.getcwd(-1, -1) }
    elseif scope == 'tab' then
        if not vim.api.nvim_tabpage_is_valid(key) then
            return nil
        end
        return { tab = key, cwd = vim.fn.getcwd(-1, tabnr(key)) }
    elseif scope == 'win' then
        if not vim.api.nvim_win_is_valid(key) then
            return nil
        end
        local tab = vim.api.nvim_win_get_tabpage(key)
        return { win = key, tab = tab, cwd = vim.fn.getcwd(key, tabnr(tab)) }
    end
    if not vim.api.nvim_buf_is_valid(key) then
        return nil
    end
    return {
        buf = key,
        name = vim.api.nvim_buf_get_name(key),
        filetype = vim.bo[key].filetype,
        buftype = vim.bo[key].buftype,
    }
end

---The key a value of that scope is cached under by default: the window, buffer or tab ID, or `true` for global.
---@param scope 'global'|'tab'|'win'|'buf'
---@param d seamline.DrawCtx
---@return integer|true
function M.scope_key(scope, d)
    if scope == 'global' then
        return true
    end
    return d[scope]
end

return M
