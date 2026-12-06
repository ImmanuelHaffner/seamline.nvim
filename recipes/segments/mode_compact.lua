-- The core mode segment with a narrow variant: the mode's full name where there is room, its first letter where
-- there is not.
local S = require 'seamline.segments'

return S.mode {
    render = function(name)
        return { variants = { ' ' .. name .. ' ', ' ' .. name:sub(1, 1) .. ' ' } }
    end,
}
