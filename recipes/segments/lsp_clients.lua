-- The language servers attached to the buffer: their names, or their count, or a single symbol as width runs out.
return {
    on = { 'BufEnter', 'LspAttach', 'LspDetach' },
    provider = function(ctx)
        local names = {}
        for _, client in ipairs(vim.lsp.get_clients { bufnr = ctx.buf }) do
            names[#names + 1] = client.name
        end
        table.sort(names)
        return #names > 0 and names or nil
    end,
    render = function(names)
        return {
            variants = {
                ' ' .. table.concat(names, ', ') .. ' ',
                (' LSP×%d '):format(#names),
                ' λ ',
            },
        }
    end,
    hl = { fg = '#8fbcbb', bg = '#3b4252' },
    priority = 30,
}
