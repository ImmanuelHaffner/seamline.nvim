-- The time of day, refreshed at the start of every minute.
return {
    scope = 'global',
    -- Evaluated after each stored value: the milliseconds until the next minute begins.
    every = function()
        return math.max(1, 60 - os.date('*t').sec) * 1000
    end,
    provider = function()
        return os.date '%H:%M'
    end,
    render = function(time)
        return ' ' .. time .. ' '
    end,
    hl = { fg = '#2e3440', bg = '#b48ead' },
    priority = 10,
}
