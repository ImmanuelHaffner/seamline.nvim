local H = require 'tests.helpers'
local spec = require 'seamline.spec'

local expect, eq = MiniTest.expect, MiniTest.expect.equality

local T = H.new_set {
    'Concepts/Line specification',
    'Concepts/Per-line overrides',
    'Segment specification',
    'Segment specification/Styles',
    'Segment specification/Slots',
    'Pipeline/Setup and reload',
    'Pipeline/Scheduling',
    'Layout/Priorities',
    'Transitions',
}

local function provider() end

---A valid configuration with one segment `x` and one line showing it; `patch` edits a copy.
local function config(patch)
    local opts = { segments = { x = { provider = provider } }, lines = { { left = { 'x' } } } }
    if patch then
        patch(opts)
    end
    return opts
end

local function normalize(opts)
    local normalized, errors = spec.normalize(opts)
    eq(errors, {})
    return assert(normalized)
end

local function errors_of(opts)
    local normalized, errors = spec.normalize(opts)
    eq(normalized, nil)
    return errors
end

T['defaults are filled in'] = function()
    local x = normalize(config()).segments.x
    eq({
        name = x.name,
        scope = x.scope,
        priority = x.priority,
        shrink = x.shrink,
        timeout = x.timeout,
        retries = x.retries,
        retry_delay = x.retry_delay,
        async = x.async,
        align = x.align,
        on = x.on,
        volatile = x.volatile,
    }, {
        name = 'x',
        scope = 'buf',
        priority = 50,
        shrink = 50,
        timeout = 10000,
        retries = 2,
        retry_delay = 1000,
        async = false,
        align = 'left',
        on = {},
        volatile = true,
    })
end

T['shrink defaults to priority'] = function()
    local x = normalize(config(function(o)
        o.segments.x.priority = 90
    end)).segments.x
    eq({ x.priority, x.shrink }, { 90, 90 })
end

T['segments with on or every are not volatile'] = function()
    local c = normalize(config(function(o)
        o.segments.a = { provider = provider, on = 'BufEnter' }
        o.segments.b = { provider = provider, every = 500 }
    end))
    eq({ c.segments.a.volatile, c.segments.b.volatile }, { false, false })
end

T['an empty on declares a constant, not a volatile segment'] = function()
    local c = normalize(config(function(o)
        o.segments.x.on = {}
    end))
    eq({ c.segments.x.volatile, c.segments.x.on }, { false, {} })
end

T['volatile is derived, never accepted'] = function()
    eq(
        errors_of(config(function(o)
            o.segments.x.volatile = false
        end)),
        { 'segments.x.volatile: unknown field' }
    )
end

T['line fields default from setup'] = function()
    local c = normalize(config(function(o)
        o.fill = '#101010'
        o.centering = 'gap'
        o.lines = { { fill = 'Normal', left = { 'x' } }, { left = { 'x' } } }
    end))
    eq({ c.lines[1].fill, c.lines[2].fill }, { 'Normal', '#101010' })
    eq({ c.lines[1].centering, c.lines[2].centering }, { 'gap', 'gap' })
end

T['line fields have defaults without setup'] = function()
    local line = normalize(config()).lines[1]
    eq({ line.fill, line.edges, line.centering }, { 'StatusLine', false, 'window' })
    eq(line.transitions, spec.DEFAULT_TRANSITIONS)
    eq({ line.left[1].name, line.center, line.right }, { 'x', {}, {} })
end

T['a line can turn inherited edges off'] = function()
    local c = normalize(config(function(o)
        o.edges = true
        o.lines = { { edges = false, left = { 'x' } }, { left = { 'x' } } }
    end))
    eq({ c.lines[1].edges, c.lines[2].edges }, { false, true })
end

T['transitions are normalised to cells'] = function()
    local c = normalize(config(function(o)
        o.transitions =
            { left = { { '>', ink = 'left' } }, right = { { '🮞', ink = 'right' }, { '🮜', ink = 'left' } } }
        o.segments.x.transition = { { '|', ink = 'fg' } }
    end))
    eq(c.lines[1].transitions, {
        left = { { glyph = '>', ink = 'left' } },
        right = { { glyph = '🮞', ink = 'right' }, { glyph = '🮜', ink = 'left' } },
    })
    eq(c.segments.x.transition, { { glyph = '|', ink = 'fg' } })
end

T['default transitions are powerline arrows'] = function()
    eq(spec.DEFAULT_TRANSITIONS, {
        left = { { glyph = '\u{e0b0}', ink = 'left' } },
        right = { { glyph = '\u{e0b2}', ink = 'right' } },
        same = { { glyph = '\u{e0b1}', ink = 'fg' } },
    })
end

T['terminators are normalised to cells and default to none'] = function()
    local c = normalize(config(function(o)
        o.terminators = { left = { right = { { ')', ink = 'left' } } }, center = { left = { { '(', ink = 'right' } } } }
        o.lines = { { left = { 'x' } }, { terminators = {}, left = { 'x' } } }
    end))
    eq(c.lines[1].terminators, {
        left = { right = { { glyph = ')', ink = 'left' } } },
        center = { left = { { glyph = '(', ink = 'right' } } },
    })
    eq(c.lines[2].terminators, {})
    eq(normalize(config()).lines[1].terminators, {})
end

T['on is normalised to triggers'] = MiniTest.new_set {
    parametrize = {
        { 'DirChanged', { { event = 'DirChanged' } } },
        { { 'BufEnter', 'BufLeave' }, { { event = 'BufEnter' }, { event = 'BufLeave' } } },
        { { { 'User', pattern = 'GitHead' } }, { { event = 'User', pattern = 'GitHead' } } },
        {
            { 'FocusGained', { 'User', pattern = { 'A', 'B' } } },
            { { event = 'FocusGained' }, { event = 'User', pattern = { 'A', 'B' } } },
        },
    },
}
T['on is normalised to triggers']['form'] = function(on, triggers)
    eq(
        normalize(config(function(o)
            o.segments.x.on = on
        end)).segments.x.on,
        triggers
    )
end

T['a trigger keeps its target'] = function()
    local target = function() end
    local trigger = normalize(config(function(o)
        o.segments.x.on = { { 'DiagnosticChanged', target = target } }
    end)).segments.x.on[1]
    eq(trigger.target, target)
end

T['line entries keep their overrides'] = function()
    local c = normalize(config(function(o)
        o.segments.x.priority = 20
        o.lines = { { right = { { 'x', priority = 95, hl = { fg = 'Comment', force = true } } } } }
    end))
    local entry = c.lines[1].right[1]
    eq(entry.name, 'x')
    eq(entry.overrides.priority, 95)
    eq(entry.overrides.hl, { fg = 'Comment', force = true })
    eq({ entry.priority, entry.shrink }, { 95, 95 })
end

T['an overridden priority keeps an explicit shrink'] = function()
    local entry = normalize(config(function(o)
        o.segments.x.priority = 90
        o.segments.x.shrink = 30
        o.lines = { { left = { { 'x', priority = 95 } } } }
    end)).lines[1].left[1]
    eq({ entry.priority, entry.shrink }, { 95, 30 })
end

T['the configuration is copied'] = function()
    local opts = config(function(o)
        o.segments.x.hl = { bg = '#000000' }
    end)
    local c = normalize(opts)
    opts.segments.x.hl.bg = '#ffffff'
    eq(c.segments.x.hl, { bg = '#000000' })
end

T['an empty setup is valid'] = function()
    eq(normalize(nil), { segments = {}, lines = {}, override_local = false })
    eq(normalize({}).override_local, false)
end

-- Each case: a description, the single error it must produce, and a patch to the valid configuration.
-- stylua: ignore
T['every rejection the design names'] = MiniTest.new_set {
    parametrize = {
        { 'unknown setup field', 'colours: unknown field',
          function(o) o.colours = {} end },
        { 'unknown segment field', 'segments.x.condition: unknown field',
          function(o) o.segments.x.condition = provider end },
        { 'unknown line field', 'lines[1].middle: unknown field',
          function(o) o.lines[1].middle = {} end },
        { 'missing provider', 'segments.x.provider: is required',
          function(o) o.segments.x.provider = nil end },
        { 'provider not a function', 'segments.x.provider: must be a function',
          function(o) o.segments.x.provider = 'git' end },
        { 'render and fit', 'segments.x.fit: cannot be combined with render',
          function(o) o.segments.x.render = provider; o.segments.x.fit = provider end },
        { 'shrink above priority', 'segments.x.shrink: must not exceed priority (30)',
          function(o) o.segments.x.priority = 30; o.segments.x.shrink = 90 end },
        { 'shrink above the default priority', 'segments.x.shrink: must not exceed priority (50)',
          function(o) o.segments.x.shrink = 60 end },
        { 'negative priority', 'segments.x.priority: must be a non-negative integer',
          function(o) o.segments.x.priority = -1 end },
        { 'fractional shrink', 'segments.x.shrink: must be a non-negative integer',
          function(o) o.segments.x.shrink = 1.5 end },
        { 'non-integer width', 'segments.x.width: must be a non-negative integer',
          function(o) o.segments.x.width = '10' end },
        { 'negative timeout', 'segments.x.timeout: must be a non-negative integer',
          function(o) o.segments.x.timeout = -5 end },
        { 'fractional retries', 'segments.x.retries: must be a non-negative integer',
          function(o) o.segments.x.retries = 0.5 end },
        { 'infinite retry_delay', 'segments.x.retry_delay: must be a non-negative integer',
          function(o) o.segments.x.retry_delay = math.huge end },
        { 'negative debounce', 'segments.x.debounce: must be a non-negative integer',
          function(o) o.segments.x.debounce = -1 end },
        { 'non-integer throttle', 'segments.x.throttle: must be a non-negative integer',
          function(o) o.segments.x.throttle = 2.5 end },
        { 'zero every', 'segments.x.every: must be a positive integer or a function',
          function(o) o.segments.x.every = 0 end },
        { 'width with fit', 'segments.x.fit: cannot be combined with width (a slot has no slack)',
          function(o) o.segments.x.width = 10; o.segments.x.fit = provider end },
        { 'width with shrink', 'segments.x.shrink: cannot be combined with width (a slot has no slack)',
          function(o) o.segments.x.width = 10; o.segments.x.shrink = 10 end },
        { 'debounce with throttle', 'segments.x.throttle: cannot be combined with debounce',
          function(o) o.segments.x.debounce = 100; o.segments.x.throttle = 100 end },
        { 'unknown scope', "segments.x.scope: must be one of 'global', 'tab', 'win', 'buf'",
          function(o) o.segments.x.scope = 'window' end },
        { 'unknown align', "segments.x.align: must be one of 'left', 'right'",
          function(o) o.segments.x.align = 'center' end },
        { 'unknown centering', "centering: must be one of 'window', 'gap'",
          function(o) o.centering = 'axis' end },
        { 'unknown line centering', "lines[1].centering: must be one of 'window', 'gap'",
          function(o) o.lines[1].centering = 'axis' end },
        { 'unknown event', "segments.x.on: unknown event 'GitChanged'",
          function(o) o.segments.x.on = 'GitChanged' end },
        { 'unknown event in a list', "segments.x.on[2]: unknown event 'Nope'",
          function(o) o.segments.x.on = { 'BufEnter', 'Nope' } end },
        { 'unknown event in a trigger', "segments.x.on[1][1]: unknown event 'Nope'",
          function(o) o.segments.x.on = { { 'Nope', pattern = 'x' } } end },
        { 'unwrapped trigger', 'segments.x.on.pattern: unknown field (wrap each trigger in a table)',
          function(o) o.segments.x.on = { 'User', pattern = 'GitHead' } end },
        { 'unknown trigger field', 'segments.x.on[1].buffer: unknown field',
          function(o) o.segments.x.on = { { 'User', buffer = 1 } } end },
        { 'override outside the allowed fields', 'lines[1].left[1].provider: cannot be overridden per line',
          function(o) o.lines[1].left = { { 'x', provider = provider } } end },
        { 'override of scope', 'lines[1].left[1].scope: cannot be overridden per line',
          function(o) o.lines[1].left = { { 'x', scope = 'win' } } end },
        { 'unknown override field', 'lines[1].left[1].colour: unknown field',
          function(o) o.lines[1].left = { { 'x', colour = 'red' } } end },
        { 'override shrink above priority', 'lines[1].left[1].shrink: must not exceed priority (10)',
          function(o) o.lines[1].left = { { 'x', priority = 10, shrink = 20 } } end },
        { 'priority below shrink', "lines[1].left[1].priority: must not be below the segment's shrink (40)",
          function(o) o.segments.x.shrink = 40; o.lines[1].left = { { 'x', priority = 30 } } end },
        { 'override shrink of a slot', 'lines[1].left[1].shrink: cannot be combined with width (a slot has no slack)',
          function(o) o.segments.x.width = 4; o.lines[1].left = { { 'x', shrink = 1 } } end },
        { 'unknown segment in a line', "lines[1].right[1]: unknown segment 'gti'",
          function(o) o.lines[1].right = { 'gti' } end },
        { 'line entry without a name', 'lines[1].left[1][1]: must be the name of a segment',
          function(o) o.lines[1].left = { { priority = 3 } } end },
        { 'line without entries', 'lines[1]: has no entries',
          function(o) o.lines[1].left = {} end },
        { 'group not a list', 'lines[1].left: must be a list of line entries',
          function(o) o.lines[1].left = 'x' end },
        { 'when not a function', 'lines[1].when: must be a function',
          function(o) o.lines[1].when = true end },
        { 'malformed fill colour', 'fill: must be #rrggbb or the name of a highlight group',
          function(o) o.fill = '#12345' end },
        { 'malformed hl colour', 'segments.x.hl.bg: must be #rrggbb or the name of a highlight group',
          function(o) o.segments.x.hl = { bg = '#xyzxyz' } end },
        { 'unknown hl field', 'segments.x.hl.background: unknown field',
          function(o) o.segments.x.hl = { background = '#000000' } end },
        { 'force outside a line entry', 'segments.x.hl.force: unknown field (only a line entry may force its hl)',
          function(o) o.segments.x.hl = { fg = 'Comment', force = true } end },
        { 'non-boolean attribute', 'segments.x.hl.bold: must be a boolean',
          function(o) o.segments.x.hl = { bold = 1 } end },
        { 'transitions without right', 'transitions.right: is required',
          function(o) o.transitions = { left = { { '>', ink = 'left' } } } end },
        { 'terminators not a table', 'terminators: must be a table { left?, center?, right? }',
          function(o) o.terminators = ')' end },
        { 'terminator of an unknown group', 'lines[1].terminators.middle: unknown field',
          function(o) o.lines[1].terminators = { middle = {} } end },
        { 'terminator of an unknown end', 'terminators.left.after: unknown field',
          function(o) o.terminators = { left = { after = {} } } end },
        { 'terminator cell without ink', 'terminators.right.left[1].ink: is required',
          function(o) o.terminators = { right = { left = { { '(' } } } } end },
        { 'cell without ink', 'segments.x.transition[1].ink: is required',
          function(o) o.segments.x.transition = { { '|' } } end },
        { 'cell with unknown ink', "segments.x.transition[1].ink: must be one of 'left', 'right', 'fg'",
          function(o) o.segments.x.transition = { { '|', ink = 'bg' } } end },
        { 'cell without glyph', 'segments.x.transition[1][1]: must be the glyph, a string',
          function(o) o.segments.x.transition = { { ink = 'fg' } } end },
        { 'handler not a function', 'segments.x.on_click.errors: must be a function',
          function(o) o.segments.x.on_click = { errors = 'qf' } end },
        { 'override_local not a boolean', 'override_local: must be a boolean',
          function(o) o.override_local = 'yes' end },
        { 'segment not a table', 'segments.y: must be a table',
          function(o) o.segments.y = provider end },
    },
}
T['every rejection the design names']['is reported'] = function(_, error, patch)
    eq(errors_of(config(patch)), { error })
end

T['User is an accepted event'] = function()
    normalize(config(function(o)
        o.segments.x.on = { { 'User', pattern = 'AnythingAtAll' } }
    end))
end

T['all errors are reported at once'] = function()
    local errors = errors_of(config(function(o)
        o.segments.x.priority = -1
        o.segments.x.scope = 'window'
        o.lines[1].right = { 'missing' }
    end))
    eq(#errors, 3)
end

T['errors name their field even in an invalid segment'] = function()
    -- An invalid segment is not reported a second time from the line that names it.
    eq(
        errors_of(config(function(o)
            o.segments.x.provider = nil
        end)),
        { 'segments.x.provider: is required' }
    )
end

T['setup options that are not a table are rejected'] = function()
    expect.no_error(function()
        eq(errors_of 'oops', { 'opts: must be a table' })
    end)
end

return T
