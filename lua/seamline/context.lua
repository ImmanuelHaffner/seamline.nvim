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

local function tabnr(tab)
    return vim.api.nvim_tabpage_get_number(tab)
end

---The context of the statusline Neovim is drawing, or of window `win`.
---@param win? integer default `g:statusline_winid`, else the current window
---@return seamline.DrawCtx
function M.draw_ctx(win)
    win = win or vim.g.statusline_winid
    if not win or win == 0 or not vim.api.nvim_win_is_valid(win) then
        win = vim.api.nvim_get_current_win()
    end
    local buf = vim.api.nvim_win_get_buf(win)
    local tab = vim.api.nvim_win_get_tabpage(win)
    return {
        win = win,
        buf = buf,
        tab = tab,
        cwd = vim.fn.getcwd(win, tabnr(tab)),
        filetype = vim.bo[buf].filetype,
        buftype = vim.bo[buf].buftype,
        active = win == vim.api.nvim_get_current_win(),
        budget = vim.o.laststatus == 3 and vim.o.columns or vim.api.nvim_win_get_width(win),
    }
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
