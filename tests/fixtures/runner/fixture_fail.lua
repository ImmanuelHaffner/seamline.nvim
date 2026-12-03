local T = MiniTest.new_set()

T['fails'] = function()
    MiniTest.expect.equality(1, 2)
end

return T
