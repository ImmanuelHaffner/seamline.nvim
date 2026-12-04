local H = require 'tests.helpers'
local render = require 'seamline.render'

local expect, eq = MiniTest.expect, MiniTest.expect.equality

local T = H.new_set({
    'Segment specification',
    'Segment specification/Styles',
    'Segment specification/Fixed, variant and adaptive segments',
    'Pipeline/Cache',
    'Highlights',
}, { hooks = { pre_case = render.reset } })

---A group_of that names a style by its sorted fields and records every style it is asked for.
local function recorder()
    local styles = {}
    return function(style)
        table.insert(styles, style)
        local keys = vim.tbl_keys(style)
        table.sort(keys)
        local parts = vim.tbl_map(function(k)
            return k .. '=' .. tostring(style[k])
        end, keys)
        return '[' .. table.concat(parts, ',') .. ']'
    end,
        styles
end

local function serialize(content, base)
    local group_of = recorder()
    return render.serialize(assert(render.content(content)), base, group_of)
end

local function widths(fitter, targets)
    return vim.tbl_map(function(w)
        local r = fitter.fit(w)
        return r and r.width or false
    end, targets)
end

T['percent signs are escaped in text'] = function()
    eq(serialize '50%', '%#[]#50%%%#[]#')
    eq(render.content('50%').width, 3)
end

T['raw chunks pass unescaped'] = function()
    local rendered = render.content { { raw = '%S', width = 10 } }
    eq(rendered.width, 10)
    eq(serialize { { raw = '%S', width = 10 } }, '%#[]#%S%#[]#')
end

T['raw width is measured once'] = function()
    local api, calls = vim.api, 0
    local original = api.nvim_eval_statusline
    api.nvim_eval_statusline = function(...)
        calls = calls + 1
        return original(...)
    end
    MiniTest.finally(function()
        api.nvim_eval_statusline = original
    end)
    for _ = 1, 3 do
        eq(render.content({ { raw = '%4(ab%)' } }).width, 4)
    end
    eq(calls, 1)
end

T['wide glyphs count their cells'] = function()
    eq(render.content('\u{f418}').width, 1)
    eq(render.content('漢').width, 2)
    eq(render.content({ 'a', { '漢字', fg = '#ff0000' } }).width, 5)
end

T['empty content hides'] = MiniTest.new_set { parametrize = { { nil }, { false }, { '' }, { {} }, { { '', { '' } } } } }
T['empty content hides']['form'] = function(content)
    eq(render.content(content), nil)
end

T['a list of chunks keeps each chunk'] = function()
    local rendered = render.content { ' E1', { ' W2', fg = '#ffaa00', bold = true }, { ' x', click = 'errors' } }
    eq(rendered.width, 8)
    eq(
        vim.tbl_map(function(c)
            return { c.text, c.style, c.click }
        end, rendered.chunks),
        {
            { ' E1', {} },
            { ' W2', { fg = '#ffaa00', bold = true } },
            { ' x', {}, 'errors' },
        }
    )
end

T['malformed content is rejected'] = MiniTest.new_set {
    parametrize = {
        { 42, 'content must be a string or a list of chunks, not a number' },
        { { ' x', fg = 'Red' }, 'content: unknown field "fg" (wrap a single chunk in a list)' },
        { { { ' x', colour = 'Red' } }, 'chunk 1: unknown field "colour"' },
        { { 'a', { raw = '%S', 'text' } }, 'chunk 2: raw must be a string, without text' },
        { { { 'a', width = 3 } }, 'chunk 1: width is only for raw chunks' },
        { { { raw = '%S', width = -1 } }, 'chunk 1: width must be a non-negative integer' },
        { { { fg = 'Red' } }, 'chunk 1: needs text, a string, or raw' },
        { { { 'a', click = print } }, 'chunk 1: click must name a handler' },
        { { variants = { 'a' } }, 'variants may only be returned by render, as its whole result' },
    },
}
T['malformed content is rejected']['form'] = function(content, message)
    expect.error(function()
        render.content(content)
    end, vim.pesc(message))
end

T['chunk styles merge over the base style'] = function()
    local group_of, styles = recorder()
    render.serialize(assert(render.content { { 'a', fg = '#ff0000' } }), { fg = '#000000', bg = '#222222' }, group_of)
    eq(styles[1], { fg = '#ff0000', bg = '#222222' })
end

T['the segment closes in its own style'] = function()
    local s = serialize({ 'a', { 'b', bg = '#ff0000' } }, { bg = '#222222' })
    eq(s, '%#[bg=#222222]#a%#[bg=#ff0000]#b%#[bg=#222222]#')
end

T['consecutive chunks in one style share a group switch'] = function()
    eq(serialize({ 'a', { 'b', fg = '#111111' }, 'c' }, { fg = '#111111' }), '%#[fg=#111111]#abc%#[fg=#111111]#')
end

local function segment(fields)
    return vim.tbl_extend('force', { name = 'x' }, fields)
end

T['render defaults to the identity'] = function()
    local fitter = render.fitter(segment {}, 'main', {})
    eq(fitter.natural.chunks[1].text, 'main')
end

T['render receives the value and context'] = function()
    local seen
    render.fitter(
        segment {
            render = function(value, ctx)
                seen = { value, ctx }
                return value
            end,
        },
        'v',
        { buf = 1 }
    )
    eq(seen, { 'v', { buf = 1 } })
end

T['a fixed segment has one width'] = function()
    local fitter = render.fitter(segment {}, 'abcd', {})
    eq({ fitter.natural.width, fitter.minimum.width }, { 4, 4 })
    eq(widths(fitter, { 0, 3, 4, 100 }), { 4, 4, 4, 4 })
end

T['a hidden value hides the segment'] = function()
    local fitter = render.fitter(segment {}, nil, {})
    eq({ fitter.natural, fitter.minimum, fitter.fit(100) }, {})
end

local function variants(...)
    local list = { ... }
    return segment {
        render = function()
            return { variants = list }
        end,
    }
end

T['variants fit longest first'] = function()
    local fitter = render.fitter(variants(('b'):rep(12), 'abc'), nil, {})
    eq(widths(fitter, { 12, 11, 3, 0, math.huge }), { 12, 3, 3, 3, 12 })
    eq({ fitter.natural.width, fitter.minimum.width }, { 12, 3 })
end

T['variants out of order still fit monotonically'] = function()
    local fitter = render.fitter(variants('abc', ('b'):rep(12), 'abcdefg'), nil, {})
    eq(widths(fitter, { 0, 3, 6, 7, 11, 12 }), { 3, 3, 3, 7, 7, 12 })
end

T['hidden variants are dropped'] = function()
    eq(widths(render.fitter(variants('', 'ab', false), nil, {}), { 0, 5 }), { 2, 2 })
    eq(render.fitter(variants('', false), nil, {}).natural, nil)
end

---An adaptive segment returning `width` characters, capped at `natural`, at least `min`; counts its calls.
local function adaptive(natural, min)
    local calls = {}
    return segment {
        fit = function(_, _, width)
            table.insert(calls, width)
            return ('x'):rep(math.max(min, math.min(natural, width)))
        end,
    },
        calls
end

T['adaptive fit is memoised per width'] = function()
    local seg, calls = adaptive(30, 8)
    local fitter = render.fitter(seg, nil, {})
    local before = #calls
    eq(fitter.fit(20).width, 20)
    eq(fitter.fit(20).width, 20)
    eq(#calls - before, 1)
end

T['natural and minimum widths'] = function()
    local fitter = render.fitter(adaptive(30, 8), nil, {})
    eq({ fitter.natural.width, fitter.minimum.width }, { 30, 8 })
    eq(fitter.natural, fitter.fit(render.UNLIMITED))
    eq(fitter.minimum, fitter.fit(0))
end

T['the natural width is asked for as an integer'] = function()
    local fitter = render.fitter(
        segment {
            fit = function(value, _, width)
                return value:sub(1, width - 2)
            end,
        },
        'abcdef',
        {}
    )
    eq(fitter.natural.width, 6)
end

T['an adaptive segment hidden at full width is hidden'] = function()
    local fitter = render.fitter(
        segment {
            fit = function()
                return nil
            end,
        },
        nil,
        {}
    )
    eq({ fitter.natural, fitter.minimum }, {})
end

T['variants from fit are rejected'] = function()
    expect.error(function()
        render.fitter(
            segment {
                fit = function()
                    return { variants = { 'a' } }
                end,
            },
            nil,
            {}
        )
    end, 'segment x: fit must not return variants')
end

T['fit must return its narrowest content'] = function()
    expect.error(function()
        render.fitter(
            segment {
                fit = function(_, _, width)
                    return width > 5 and 'abcdef' or nil
                end,
            },
            nil,
            {}
        )
    end, 'segment x: fit returned no content at width 0')
end

T['content errors name the segment'] = function()
    expect.error(function()
        render.fitter(segment {}, 42, {})
    end, 'segment x: content must be a string')
end

T['errors raised by render propagate unchanged'] = function()
    expect.error(function()
        render.fitter(
            segment {
                render = function()
                    error('boom', 0)
                end,
            },
            nil,
            {}
        )
    end, '^boom$')
end

return T
