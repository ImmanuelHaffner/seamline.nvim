local T = MiniTest.new_set()

T['hangs'] = function()
    vim.wait(1e9, function()
        return false
    end)
end

return T
