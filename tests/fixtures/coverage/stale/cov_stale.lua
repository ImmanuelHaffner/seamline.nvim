local T =
    MiniTest.new_set { data = { covers = { 'Pipeline', 'Pipeline/Async providers', 'Layout', 'Layout/Removed' } } }

T['names a heading that does not exist'] = function() end

return T
