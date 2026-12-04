---Configuration passed to `setup`; `seamline.spec` documents and validates its fields.
---@alias seamline.Opts table<string, any>

local cache = require 'seamline.cache'
local compose = require 'seamline.compose'
local context = require 'seamline.context'
local debug = require 'seamline.debug'
local errors = require 'seamline.errors'
local hl = require 'seamline.hl'
local render = require 'seamline.render'
local scheduler = require 'seamline.scheduler'
local spec = require 'seamline.spec'

local M = {}

---The running configuration; `nil` until a `setup` succeeds.
---@type seamline.Config?
local config
---Errors of the latest `setup` that was rejected, for `:checkhealth seamline`.
---@type string[]
local rejected = {}
---The latest string drawn per window; the groups they name are live and must survive a collection.
---@type table<integer, string>
local drawn = {}
local collection_scheduled = false
---Advanced by every teardown, so a callback scheduled for an earlier configuration does nothing.
local epoch = 0

local function collect()
    collection_scheduled = false
    local live = {}
    for win, str in pairs(drawn) do
        if vim.api.nvim_win_is_valid(win) then
            for name in str:gmatch '%%#(Seamline%d+)#' do
                live[name] = true
            end
        else
            drawn[win] = nil
        end
    end
    hl.collect(live)
end

---Removes everything the previous `setup` created: its autocmds, its cached values and stored strings, its
---errors and debug spans, pending redraws, and every highlight group it defined.
function M._teardown()
    epoch = epoch + 1
    pcall(vim.api.nvim_del_augroup_by_name, 'Seamline')
    scheduler.reset()
    cache.reset()
    render.reset()
    debug.reset()
    errors.reset()
    hl.reset()
    drawn, collection_scheduled = {}, false
end

---Configures seamline and installs it as the global statusline. Every call tears down what the previous one
---created and builds afresh; an invalid configuration is reported, and the previous one keeps running.
---@param opts? seamline.Opts
function M.setup(opts)
    local normalized, errs = spec.normalize(opts)
    if not normalized then
        rejected = errs
        vim.notify('seamline: invalid configuration\n' .. table.concat(errs, '\n'), vim.log.levels.ERROR)
        return
    end
    M._teardown()
    config, rejected = normalized, {}
    local group = vim.api.nvim_create_augroup('Seamline', { clear = true })
    vim.api.nvim_create_autocmd('ColorScheme', {
        group = group,
        callback = function()
            hl.on_colorscheme()
            vim.cmd 'redrawstatus!'
        end,
    })
    scheduler.setup(config, group)
    vim.o.statusline = "%!v:lua.require'seamline'.draw()"
    vim.cmd 'redrawstatus!'
end

---Marks the cached value of segment `name` stale, so it is computed again: the entry under `key`, such as a buffer
---number for a buffer-scoped segment, or every entry of the segment without one.
---@param name string
---@param key? any
function M.invalidate(name, key)
    if not config then
        return
    end
    if not config.segments[name] then
        error(("seamline.invalidate: unknown segment '%s'"):format(tostring(name)), 2)
    end
    scheduler.invalidate(name, key)
end

---Builds the statusline of the window Neovim is drawing; the `statusline` expression calls it.
---@return string
function M.draw()
    if not config then
        return ''
    end
    local d = context.draw_ctx()
    for i, line in ipairs(config.lines) do
        local accepted = true
        if line.when then
            local ok, result = pcall(line.when, d)
            if not ok then
                errors.report(('lines[%d].when'):format(i), result)
            end
            accepted = ok and result and true or false
        end
        if accepted then
            local ok, str, spans = pcall(compose.line, line, d, config.segments)
            if not ok then
                errors.report('draw', str)
                return ''
            end
            debug.record(d.win, spans)
            drawn[d.win] = str
            if hl.over_limit() and not collection_scheduled then
                collection_scheduled = true
                local scheduled_in = epoch
                vim.schedule(function()
                    if scheduled_in == epoch then
                        collect()
                    end
                end)
            end
            return str
        end
    end
    debug.record(d.win, nil)
    drawn[d.win] = nil
    return ''
end

---What `:checkhealth seamline` reports.
---@return { configured: boolean, rejected: string[] }
function M._status()
    return { configured = config ~= nil, rejected = rejected }
end

return M
