local T = MiniTest.new_set()

T['passes'] = function()
    MiniTest.expect.equality(1, 1)
end

return T
