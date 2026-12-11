<div align="center">

# 🧵 seamline.nvim

**A Neovim statusline whose transitions are coloured correctly by construction.**

[![CI](https://github.com/ImmanuelHaffner/seamline.nvim/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/ImmanuelHaffner/seamline.nvim/actions/workflows/ci.yml)
[![Latest release](https://img.shields.io/github/v/tag/ImmanuelHaffner/seamline.nvim?label=release&sort=semver)](https://github.com/ImmanuelHaffner/seamline.nvim/tags)
[![Neovim 0.12+](https://img.shields.io/badge/Neovim-0.12%2B-57A143?logo=neovim&logoColor=white)](https://neovim.io)
[![Made with Lua](https://img.shields.io/badge/Made%20with-Lua-2C2D72?logo=lua&logoColor=white)](https://www.lua.org)
[![Tested with mini.test](https://img.shields.io/badge/tested%20with-mini.test-blueviolet)](https://github.com/nvim-mini/mini.test)
<br>
[![Open issues](https://img.shields.io/github/issues/ImmanuelHaffner/seamline.nvim)](https://github.com/ImmanuelHaffner/seamline.nvim/issues)
[![Open pull requests](https://img.shields.io/github/issues-pr/ImmanuelHaffner/seamline.nvim)](https://github.com/ImmanuelHaffner/seamline.nvim/pulls)
[![Last commit](https://img.shields.io/github/last-commit/ImmanuelHaffner/seamline.nvim)](https://github.com/ImmanuelHaffner/seamline.nvim/commits/main)
[![Conventional Commits](https://img.shields.io/badge/Conventional%20Commits-1.0.0-FE5196?logo=conventionalcommits&logoColor=white)](https://www.conventionalcommits.org)
[![License](https://img.shields.io/github/license/ImmanuelHaffner/seamline.nvim)](LICENSE)

<img src="docs/images/hero.svg" alt="One seamline configuration drawn at 100, 80, 64 and 48 columns: segments shorten, switch to shorter variants and disappear by priority, and every transition matches the neighbours it joins" width="100%">

*One configuration at four widths: segments shorten, switch variants and drop out by priority, and every transition is drawn from the neighbours that are actually there.*

</div>

## 📖 Contents

- [✨ Features](#-features)
- [🤔 Why seamline?](#-why-seamline)
- [📦 Installation](#-installation)
- [🚀 Quick start](#-quick-start)
- [🧱 Lines](#-lines)
  - [🪟 Inactive windows and special buffers](#-inactive-windows-and-special-buffers)
- [🛠️ Writing segments](#️-writing-segments)
  - [🧬 Anatomy of a segment](#-anatomy-of-a-segment)
  - [📝 Content](#-content)
  - [🎨 Styles](#-styles)
  - [🔄 Refreshing values](#-refreshing-values)
  - [🗂️ Scopes and cache keys](#️-scopes-and-cache-keys)
  - [⏳ Async providers](#-async-providers)
  - [📏 Responding to width](#-responding-to-width)
  - [⚖️ Priorities](#️-priorities)
  - [🔲 Slots](#-slots)
  - [🖱️ Clicks](#️-clicks)
  - [🚦 Rules for segment functions](#-rules-for-segment-functions)
- [🔺 Transitions](#-transitions)
- [🧰 Core segments](#-core-segments)
- [🍳 Recipes](#-recipes)
- [⚡ Performance](#-performance)
- [🩺 Troubleshooting](#-troubleshooting)
- [🧪 Development](#-development)
- [📄 License](#-license)

## ✨ Features

- 🎨 **Seamless by construction.**
  Transitions are resolved after layout, from the segments that are actually drawn, so a chevron never shows the colour of a neighbour that is gone.
- 📐 **Responsive layout.**
  Segments are fixed, offer variants, or fit themselves to any width; a deterministic, priority-driven layout decides what shrinks and what hides, then hands spare cells back.
- 🗂️ **Caching by scope.**
  Values are cached per window, buffer, tab, globally, or under a key of your choice, so a provider runs only when its inputs change.
- 🔄 **Event- and timer-driven refresh.**
  Autocmds (including `User` patterns), timers that tick only while there is something to animate, and debouncing and throttling per cache key.
- ⏳ **Async providers.**
  A draw never waits: slow providers run outside it, with timeouts, retries with backoff, and cancellation.
- 🔺 **Any transition shape.**
  Chevrons, half circles, slants or multi-cell shapes, per line or per segment, with a separate glyph for neighbours of equal colour and optional edges.
- 🔲 **Slots.**
  Constant-width segments that redraw without laying the line out again, and that may hold items such as `%S` or `%l`.
- 🖱️ **Clicks** on whole segments or on parts of them.
- 🪟 **Several lines**, chosen per window by a predicate: dimmed inactive windows, file trees, quickfix lists.
- 🧰 **Core segments** for mode, working directory, file, git branch, diagnostics, LSP progress, search count, macro recording, showcmd, cursor and percentage.
- 🍳 **Recipes:** ready-made lines and segments, with pictures, to use, compose or copy.
- ⚡ **Fast.**
  A redraw that changes nothing costs a few microseconds, a full redraw a few dozen; benchmarks hold the draw path to its budgets.
- 🩺 **Robust.**
  An invalid configuration is reported with every error and the field at fault, a failing segment never breaks the line, and `:checkhealth seamline` lists what went wrong.

## 🤔 Why seamline?

Most statuslines draw a separator as part of the segment before it, coloured for the neighbour that segment expects to follow.
That works until the neighbour is not there: a git branch outside a repository, a diagnostics count of zero, or a segment the window is too narrow for.
The separator keeps the colour of the segment that disappeared:

<img src="docs/images/naive.svg" alt="Three lines: a naive line with mode, git and cwd; the same naive line without git, where a sliver of git's orange remains between mode and cwd; and seamline without git, where mode meets cwd cleanly">

Configurations work around it with conditions on every separator, which multiply with every optional segment and cannot know what layout will hide at the current width.

seamline removes the problem rather than the symptom.
Segments declare only their content and colours; transitions are not part of any segment.
After layout has decided which segments are visible and at which width, seamline walks the visible sequence and draws one transition at each boundary, coloured from the two neighbours that meet there.
A hidden segment therefore never leaves a transition behind, and no configuration can get a transition wrong.

## 📦 Installation

seamline requires Neovim 0.12 or later and `termguicolors`.
The default transitions are powerline glyphs, which any [Nerd Font](https://www.nerdfonts.com) provides; the `git` segment needs `git` on the `PATH`.

With [lazy.nvim](https://github.com/folke/lazy.nvim), `version = '*'` follows the latest release:

```lua
{
    'ImmanuelHaffner/seamline.nvim',
    version = '*',
    config = function()
        require('seamline').setup { --[[ see Quick start ]] }
    end,
}
```

With Neovim's built-in `vim.pack`:

```lua
vim.pack.add { { src = 'https://github.com/ImmanuelHaffner/seamline.nvim', version = vim.version.range '*' } }
require('seamline').setup { --[[ see Quick start ]] }
```

Releases follow semantic versioning; before `1.0`, a minor release may break compatibility, and every breaking change is marked as such in its commit.

## 🚀 Quick start

A line from the core segments: the mode, the working directory and the git branch on the left, diagnostics in the centre, and the cursor position and percentage on the right.

```lua
{
    'ImmanuelHaffner/seamline.nvim',
    config = function()
        local S = require 'seamline.segments'
        require('seamline').setup {
            segments = {
                mode = S.mode(),
                cwd = S.cwd { hl = { bg = '#4c566a' }, priority = 90, shrink = 30 },
                git = S.git { hl = { fg = '#d08770', bg = '#3b4252' } },
                diagnostics = S.diagnostics { hl = { bg = '#3b4252' } },
                cursor = S.cursor { hl = { fg = '#2e3440', bg = '#88c0d0' }, priority = 60 },
                percent = S.percent { hl = { fg = '#2e3440', bg = '#81a1c1' } },
            },
            lines = {
                { left = { 'mode', 'cwd', 'git' }, center = { 'diagnostics' }, right = { 'cursor', 'percent' } },
            },
        }
    end,
}
```

`setup` sets `'statusline'` and works with every `'laststatus'`, including a global statusline with `laststatus=3`.
It may be called again at any time: each call tears down everything the previous one created and builds afresh, so reloading a configuration is safe.
An invalid configuration changes nothing and is reported with every error at once, each naming the field at fault, such as `segments.cwd.shrink: must not exceed priority (30)`.
`:h seamline` is the complete reference of every field.

To start from a complete line rather than from scratch, take one of the [line recipes](recipes/README.md#-lines), such as [powerline](recipes/lines/powerline.lua) or [bubbles](recipes/lines/bubbles.lua), and adapt it; see [Recipes](#-recipes).

## 🧱 Lines

A line arranges segments in three groups, any of which may be empty.
`left` is flush with the left edge and `right` with the right edge; `center` sits on the window's axis, or in the gap between the sides when one of them reaches past its half.
The gaps between groups are drawn in the line's `fill`.

| Field | Meaning |
|---|---|
| `left`, `center`, `right` | Lists of segment names, or of tables that override fields of a segment for this line. |
| `when` | `fun(ctx): boolean`; the first line whose `when` accepts the window draws it, and a line without one accepts every window. |
| `fill` | Colour of the gaps: `#rrggbb`, or a highlight group whose visible background is taken. Default `'StatusLine'`. |
| `transitions` | The cells drawn at boundaries, see [Transitions](#-transitions). |
| `edges` | Whether the outer edges transition against the fill. Default `false`. |
| `terminators` | The cells that end each group, whichever of its segments show, see [Transitions](#-transitions). |
| `centering` | `'window'` (default) centres on the window; `'gap'` always centres in the gap, like `%=`. |

`fill`, `transitions`, `terminators`, `edges` and `centering` given to `setup` are the defaults of every line, so a configuration sets its look once and each line overrides only what differs.

### 🪟 Inactive windows and special buffers

Lines are tried in order, so special lines come first and a line without `when` comes last.
`when` receives the draw context: `win`, `buf`, `tab`, `cwd`, `filetype`, `buftype`, `active` (whether the window is the current one) and `budget` (the cells available).

```lua
local dim = { fg = '#7b88a1', bg = '#2e3440', force = true }
lines = {
    { when = function(ctx) return ctx.filetype == 'neo-tree' end, left = { 'cwd' }, right = { { 'git', priority = 95 } } },
    { when = function(ctx) return not ctx.active end, left = { { 'file', hl = dim } }, right = { { 'cursor', hl = dim } } },
    { left = { 'mode', 'file' }, right = { 'diagnostics', 'cursor', 'percent' } },
},
```

<img src="docs/images/inactive.svg" alt="The active window's line with mode, file, diagnostics, cursor and percentage, and below it the inactive window's line with only the file and the cursor, dimmed" width="100%">

A line entry such as `{ 'file', hl = dim }` overrides `hl`, `priority`, `shrink`, `transition` or `on_click` for that line only.
The value stays shared: a segment drawn by three lines still runs its provider once per cache key.
An overriding `hl` replaces the segment's base style, while chunks keep their own colours; with `force = true` it is merged over every chunk too, which is what dimming needs.

Windows that set their own `'statusline'`, such as quickfix lists, are left alone by default.
`override_local = true` in `setup` takes them over, so lines can match them with `when`, for instance on `ctx.filetype == 'qf'`.
The [special windows recipe](recipes/README.md#-special-windows) has lines for file trees, oil.nvim, quickfix and location lists, terminals and help, and shows how to put them in front of your own.

## 🛠️ Writing segments

The core segments are ordinary segment specifications built from the same fields as yours, so everything below applies to both.
The [segment recipes](recipes/README.md#-segments) are worked examples of these features, each commented with why it is built as it is.

### 🧬 Anatomy of a segment

A segment has two halves.
Its **provider** produces a *value*, such as a branch name or a list of counts; it is the expensive half, cached, and possibly asynchronous.
Its **renderer** turns the value into *content* for a given width; it is cheap and pure, so layout can try a segment at any width without running its provider again.

```lua
segments = {
    encoding = {
        on = { 'BufEnter', { 'OptionSet', pattern = { 'fileencoding', 'fileformat' } } },
        provider = function(ctx)
            local bo = vim.bo[ctx.buf]
            local enc = bo.fileencoding ~= '' and bo.fileencoding or vim.o.encoding
            if enc == 'utf-8' and bo.fileformat == 'unix' then return nil end -- the usual: nothing to show
            return enc .. ' ' .. bo.fileformat
        end,
        render = function(text) return ' ' .. text .. ' ' end,
        hl = { fg = '#ebcb8b', bg = '#434c5e' },
        priority = 30,
    },
},
```

A value of `nil` or `false` hides the segment, and it then takes neither space nor a transition.
Visibility is part of the cached value, so there is no separate condition that runs on every redraw.

Every field of a segment:

| Field | Meaning |
|---|---|
| `provider` | `fun(ctx): value`, or `fun(ctx, done)` with `async = true`. Required. |
| `render` | `fun(value, ctx): content`; default the identity. |
| `fit` | `fun(value, ctx, width): content`, instead of `render`, for a segment that fits any width. |
| `hl` | Base style, or `fun(value, ctx): style`. |
| `scope` | `'global'`, `'tab'`, `'win'` or `'buf'` (default): what the value may depend on. |
| `key` | `fun(ctx): string\|number`, a cache key derived from the scope context. |
| `on` | Events that make the value stale. |
| `every` | Milliseconds between refreshes, or `fun(value): ms?`. |
| `debounce`, `throttle` | Milliseconds; rate limits on refreshes, per cache key. |
| `async`, `placeholder`, `timeout`, `retries`, `retry_delay` | Asynchronous providers; defaults `false`, nothing, 10000, 2 and 1000. |
| `priority`, `shrink` | Levels at which the segment is hidden and at which it gives up width; default 50 and `priority`. |
| `width`, `align` | A constant width in cells, padded on the right, or on the left with `align = 'right'`. |
| `transition` | Cells replacing the line's transition at the boundary this segment owns. |
| `on_click` | `fun(value, ctx, click)`, or a table of named handlers. |

Unknown fields are errors, so a misspelt field is never silently ignored.

### 📝 Content

`render` and `fit` return content in one of three forms:

- **A string**, drawn as plain text; `%` is escaped, so text never needs `%%`.
- **A list of chunks**, each a string or a table `{ text, <style fields>, click = name }`.
  A chunk's style is merged over the segment's `hl`, so a chunk that sets only `fg` keeps the segment's background.
  `{ raw = '%l', width = n }` passes a statusline item through unescaped; a raw chunk without `width` is measured once.
- **`{ variants = { content, ... } }`**, from `render` only: alternatives, of which the widest that fits is drawn; see [Responding to width](#-responding-to-width).

`nil`, `false`, `''` and a list of empty chunks hide the segment, like a `nil` value.

```lua
segments = {
    words = {
        on = { 'BufEnter', 'TextChanged', 'InsertLeave' },
        debounce = 300,
        provider = function(ctx)
            if vim.bo[ctx.buf].filetype ~= 'markdown' then return nil end
            local n = 0
            for _, line in ipairs(vim.api.nvim_buf_get_lines(ctx.buf, 0, -1, false)) do
                n = n + select(2, line:gsub('%S+', ''))
            end
            return n
        end,
        render = function(n)
            return { { ' ' .. n, bold = true }, { ' words ', fg = '#a3be8c' } }
        end,
        hl = { fg = '#eceff4', bg = '#4c566a' },
    },
},
```

### 🎨 Styles

A style is a table of `fg`, `bg` and `sp`, each `#rrggbb` or the name of a highlight group whose visible colour is taken, and the attributes `bold`, `italic`, `underline`, `undercurl`, `underdouble`, `underdotted`, `underdashed`, `strikethrough`, `reverse`, `standout`, `nocombine` and `altfont`.
A style without a background takes the line's fill, and one without a foreground that of the fill's highlight group, or of `StatusLine`.

The provider returns data and never styling, because its value is shared by every line that shows the segment, and those lines may style it differently.
Colour comes from `hl` and from the chunks that `render` and `fit` return.
`hl` may be a function of the value, evaluated once whenever a value is stored rather than on every redraw:

```lua
segments = {
    errors = {
        on = 'DiagnosticChanged',
        provider = function(ctx) return #vim.diagnostic.get(ctx.buf, { severity = vim.diagnostic.severity.ERROR }) end,
        render = function(n) return (' E%d '):format(n) end,
        hl = function(n)
            return n > 0 and { fg = '#2e3440', bg = '#bf616a', bold = true } or { fg = '#a3be8c', bg = '#3b4252' }
        end,
    },
},
```

Transitions read the colours at a segment's edges, from its first and last chunks, so a segment whose chunks change background still meets its neighbours seamlessly.
seamline creates one highlight group per distinct style, named `Seamline<n>`, and redefines them on `ColorScheme`.

### 🔄 Refreshing values

A value is computed when a statusline first shows it and is then reused until something marks it stale.

- **`on`** names the events that do: an event name, a list, or entries `{ event, pattern = ..., target = fun(args): key? }`.
  By default a buffer event, such as `BufEnter` or `DiagnosticChanged`, refreshes a buffer-scoped segment's entry for that buffer, a cursor event the entry of the current window or buffer, and any other event every entry of the segment.
  A trigger's `target` returns the key to refresh instead, or `nil` for all.
- **`every = ms`** refreshes on a timer.
  `every = fun(value): ms?` is evaluated after each stored value and sets that entry's interval, and `nil` stops it, so a spinner ticks only while there is something to show.
- **`debounce = ms`** applies a refresh once none has arrived for `ms`; **`throttle = ms`** applies the first at once and at most one per `ms` after it.
  Both keep their state per cache key, so a stream of refreshes for one buffer never delays another's.
- **`on = {}`** declares a constant: the value is computed once per key, which suits content Neovim evaluates by itself, such as `%p`.
  A segment with neither `on` nor `every` is volatile and runs its provider on every redraw; that is rarely what you want.

```lua
segments = {
    clock = {
        scope = 'global',
        every = 60 * 1000,
        provider = function() return os.date '%H:%M' end,
        render = function(time) return ' ' .. time .. ' ' end,
        hl = { fg = '#2e3440', bg = '#b48ead' },
        priority = 10,
    },
    recording = {
        scope = 'global',
        on = { 'RecordingEnter', 'RecordingLeave' },
        every = function(r) return r and 500 or nil end, -- blink while recording
        provider = function()
            local reg = vim.fn.reg_recording()
            if reg == '' then return nil end
            return { reg = reg, on = math.floor(vim.uv.now() / 500) % 2 == 0 }
        end,
        render = function(r) return { { r.on and ' ● ' or '   ', fg = '#bf616a' }, '@' .. r.reg .. ' ' } end,
        hl = { fg = '#eceff4', bg = '#3b4252' },
    },
},
```

Other plugins and your own autocmds refresh a segment with `require('seamline').invalidate(name, key)`, where `key` is the entry's key, such as a buffer number for a buffer-scoped segment, and without it every entry is refreshed:

```lua
-- vim-fugitive announces changes it made to the repository.
vim.api.nvim_create_autocmd('User', {
    pattern = 'FugitiveChanged',
    callback = function() require('seamline').invalidate 'git' end,
})
```

### 🗂️ Scopes and cache keys

The scope says what a value may depend on, and so what its functions receive as `ctx`, the *scope context*:

| Scope | Cached per | Scope context |
|---|---|---|
| `global` | session | `cwd`, the global one |
| `tab` | tab page | `tab`, `cwd` (the tab's) |
| `win` | window | `win`, `tab`, `cwd` (the window's, honouring `:lcd`) |
| `buf` (default) | buffer | `buf`, `name`, `filetype`, `buftype` |

A value that depends on state outside its context, such as the mode or a global variable, must name events in `on` that cover that state.

`key = fun(ctx)` derives the cache key from the scope context instead, so a value can be shared more widely than its scope.
The core `git` segment is scoped to windows but keyed by directory, so every window in one directory shares one branch, and a new window in a known directory shows it at once.
The same pattern, for the name of the directory:

```lua
segments = {
    project = {
        scope = 'win',
        key = function(ctx) return ctx.cwd end, -- one entry per directory, shared by its windows
        on = 'DirChanged',
        provider = function(ctx) return vim.fs.basename(ctx.cwd) end,
        render = function(name) return ' ' .. name .. ' ' end,
    },
},
```

Each segment keeps at most 64 entries under a custom key, dropping the least recently displayed.

### ⏳ Async providers

Anything slow runs asynchronously.
With `async = true` the provider is called as `provider(ctx, done)` outside any redraw and delivers by calling `done(value)` once, or `done(nil, err)` on failure.
`done` may be called from a fast context such as a `vim.system` callback, and the provider may return a handle, an object with a `kill` method or a function, through which seamline cancels a run that times out.

```lua
segments = {
    dirty = {
        scope = 'win',
        key = function(ctx) return ctx.cwd end,
        async = true,
        on = { 'DirChanged', 'FocusGained', 'BufWritePost' },
        throttle = 2000,
        provider = function(ctx, done)
            return vim.system({ 'git', 'status', '--porcelain' }, { cwd = ctx.cwd, text = true }, function(r)
                if r.code ~= 0 then return done(nil) end -- not a repository: nothing to show
                local changed = select(2, r.stdout:gsub('\n', ''))
                done(changed > 0 and changed or nil)
            end)
        end,
        render = function(n) return ' ±' .. n .. ' ' end,
        placeholder = ' … ',
        hl = { fg = '#ebcb8b', bg = '#3b4252' },
    },
},
```

A redraw never waits: it shows the last value, stale or not, or the `placeholder` before the first one, or nothing.
A run starts as soon as a displayed entry is marked stale, or when a redraw finds an entry stale or empty; an entry that nothing displays only catches up when it is next drawn, so an event that concerns forty buffers runs the provider for the few on screen.
An entry has one run at a time, and a value that was already outdated when it arrived is still stored, followed at once by the next run.

A run fails on `done(nil, err)`, an error, or after `timeout` milliseconds (10000).
It is retried `retries` times (2), after `retry_delay` milliseconds (1000) and twice as long for each further attempt, and a new invalidation starts over with a full set of attempts.
A failure keeps the previous value on screen, and only giving up is notified.
A provider that means "nothing to show" delivers `nil`, which hides the segment and is never retried.

### 📏 Responding to width

A segment responds to the width it gets in one of three ways:

- **Fixed:** `render` returns plain content, and the segment is drawn whole or hidden.
- **Variants:** `render` returns `{ variants = { ... } }`, and the segment is drawn in the widest variant that fits, or hidden.
- **Adaptive:** `fit(value, ctx, width)` returns the widest content no wider than `width`, or its narrowest content when nothing fits, so the segment can take any width between its narrowest and its natural one.

```lua
segments = {
    clients = {
        on = { 'LspAttach', 'LspDetach', 'BufEnter' },
        provider = function(ctx)
            local names = vim.tbl_map(function(c) return c.name end, vim.lsp.get_clients { bufnr = ctx.buf })
            return #names > 0 and names or nil
        end,
        render = function(names)
            return { variants = { ' ' .. table.concat(names, ', ') .. ' ', (' LSP×%d '):format(#names), ' λ ' } }
        end,
        hl = { fg = '#8fbcbb', bg = '#3b4252' },
        priority = 30,
    },
    title = {
        on = { 'BufEnter', 'BufFilePost' },
        provider = function(ctx)
            local name = vim.fn.fnamemodify(ctx.name, ':t')
            return name ~= '' and name or nil
        end,
        fit = function(name, _, width)
            if vim.api.nvim_strwidth(name) + 2 <= width then return ' ' .. name .. ' ' end
            return ' ' .. vim.fn.strcharpart(name, 0, math.max(width - 3, 1)) .. '… '
        end,
        hl = { bg = '#434c5e' },
        priority = 70,
        shrink = 20,
    },
},
```

`fit` must be pure and monotone, since layout calls it at whatever widths it tries: a wider `width` never yields narrower content.
Hiding is what `priority` decides, so a `fit` that draws at its natural width must draw at every narrower one, returning its narrowest content rather than nothing.

### ⚖️ Priorities

When the line does not fit, segments give up width by level, lowest level first, and layout stops at the first level after which the line fits:

- At its **`shrink`** level a segment gives up as much of its slack, the width above its narrowest form, as the line still needs; segments on one level share the shortfall in proportion to their slack.
- At its **`priority`** level it is hidden, the one farthest from its group's anchor first: the outer edge for `left` and `right`, the middle for `center`.

Within a level, shrinking comes before hiding, and afterwards the cells left over are handed back, highest level first, to segments that shrank or were hidden.
`shrink` defaults to `priority`, so by default a segment keeps its full width until everything less important is gone; a lower `shrink` makes it give up width early yet stay visible long.
Priorities compare across all three groups.

```lua
segments = {
    mode = S.mode(),                            -- priority 100
    cwd = S.cwd { priority = 90, shrink = 30 }, -- shortens early, hides late
    git = S.git { priority = 20 },              -- variants: the branch, or only the icon
    cursor = S.cursor { priority = 60 },
},
lines = { { left = { 'mode', 'cwd', 'git' }, right = { 'cursor' } } },
```

<img src="docs/images/priorities.svg" alt="The line drawn at 64, 56, 44, 38, 28 and 20 columns">

At 64 columns everything fits.
At 56, `git` drops to its icon at level 20, and at 44 it is hidden on the same level, while `cwd` keeps its whole path.
At 38, `cwd` shortens at level 30, and at 28 the `cursor` goes at level 60.
At 20, `cwd` is hidden at level 90, and the cells it freed are enough to bring the `cursor` back.

### 🔲 Slots

A segment with `width = n` is a **slot**: always exactly `n` cells, padded by Neovim on the right, or on the left with `align = 'right'`, and truncated from the left when too long.
A slot may hold items whose width seamline cannot know, such as `%S`, and a change of its value is drawn without laying the line out again, which suits small segments that change often.
A slot has no slack, so `fit`, variants and `shrink` are not allowed with `width`.

```lua
segments = {
    position = {
        scope = 'global',
        on = {}, -- constant: Neovim evaluates %l and %c whenever it draws
        width = 9,
        align = 'right',
        provider = function() return true end,
        render = function() return { { raw = '%l:%c ' } } end,
        hl = { fg = '#2e3440', bg = '#88c0d0' },
    },
},
```

The reserved width is spent whether it is used or not, so slots are opt-in.

### 🖱️ Clicks

`on_click = fun(value, ctx, click)` makes a whole segment clickable.
A table of named handlers makes only the chunks that name one with `click = 'name'` clickable, so one segment can offer several targets:

```lua
segments = {
    branch = S.git {
        on_click = function(branch, ctx, click)
            if click.button == 'l' then vim.cmd 'Git' end -- vim-fugitive's status window
        end,
    },
    diagnostics = S.diagnostics { -- its counts name the handlers errors, warnings, info and hints
        on_click = {
            errors = function() vim.diagnostic.setqflist { severity = vim.diagnostic.severity.ERROR } end,
            warnings = function() vim.diagnostic.setqflist { severity = vim.diagnostic.severity.WARN } end,
        },
    },
},
```

A handler receives the clicked entry's value, its scope context, and `click = { button, clicks, shift, ctrl, alt, meta, win }`, where `button` is `'l'`, `'r'`, `'m'` and so on.
It runs outside any redraw and may do anything, including `seamline.invalidate` to refresh what it changed.
Transitions are never clickable, and clicks need `'mouse'`.

### 🚦 Rules for segment functions

Synchronous providers, `key`, `render`, `fit`, `hl` and `when` run while Neovim evaluates the statusline, for every window on every redraw that needs them.
They must be cheap and must only read: no switching buffers or windows, no setting options, no commands with side effects, no processes and no I/O.
Anything slow belongs in an async provider, and anything that changes state in a click handler or a `vim.schedule` callback.

Every one of them runs under `pcall`.
A failing synchronous segment is hidden, a failing async one keeps its last value, and a failing `when` rejects its line; each is notified once per session, and `:checkhealth seamline` lists them all.

## 🔺 Transitions

A transition is a list of cells, each a glyph and the side whose colour inks it.
In the `left` group a segment owns the boundary after it, in the `right` group the one before it, and the centre mirrors the two around its middle, so every transition faces the gap it borders.
`ink = 'left'` draws the glyph in the left neighbour's background over the right neighbour's, `'right'` the reverse, and `'fg'` in the owner's foreground over the other side's background.

<img src="docs/images/transitions.svg" alt="One line drawn six times: with the default chevrons; with a thin chevron between two segments of equal background; with half circles; with slants; with half circles and edges; and without transitions except a half circle after cwd and a slant before the cursor">

The rows above, top to bottom:

```lua
-- default: chevrons, and a thin chevron between equal backgrounds
transitions = {
    left = { { '\u{e0b0}', ink = 'left' } },
    right = { { '\u{e0b2}', ink = 'right' } },
    same = { { '\u{e0b1}', ink = 'fg' } },
},
-- same: the default, with git given cwd's background in this line
lines = { { left = { 'mode', 'cwd', { 'git', hl = { fg = '#d08770', bg = '#4c566a' } } }, right = { 'cursor', 'percent' } } },
-- rounded
transitions = { left = { { '\u{e0b4}', ink = 'left' } }, right = { { '\u{e0b6}', ink = 'right' } } },
-- slanted
transitions = { left = { { '\u{e0bc}', ink = 'left' } }, right = { { '\u{e0ba}', ink = 'right' } } },
-- edges: rounded, with the outer edges transitioning against the fill
edges = true,
-- per segment: no glyphs, except where a segment sets its own transition
transitions = { left = {}, right = {} },
lines = {
    {
        left = { 'mode', { 'cwd', transition = { { '\u{e0b4}', ink = 'left' } } }, 'git' },
        right = { { 'cursor', transition = { { '\u{e0ba}', ink = 'right' } } }, 'percent' },
    },
},
```

A `transitions` table replaces the default whole, so `same` is optional: without it, neighbours of equal background meet without a glyph.
A segment's `transition`, set on the segment or on its line entry, replaces the line's at the boundaries it owns where backgrounds differ.
Cells may be several, such as a centred diagonal `{ { '🮞', ink = 'right' }, { '🮜', ink = 'left' } }`, and a gap shrinks to nothing when the line is full, so the two transitions beside it then meet back to back, still correctly coloured.

A group's ends can differ from the transitions inside it.
`terminators` replaces the transition between a group's first or last visible segment and a gap or the line's edge, so the group keeps its shape whichever of its segments are hidden:

```lua
local open, close = { { '\u{e0b6}', ink = 'right' } }, { { '\u{e0b4}', ink = 'left' } }
-- pills: chevrons inside each group, every group rounded against its gaps
terminators = { left = { right = close }, center = { left = open, right = close }, right = { left = open } },
```

The ends against the line's edges, `left.left` and `right.right`, draw even without `edges`.
A terminator wins over a segment's own `transition` while that segment ends its group, and neighbours of equal background still meet with `same`.

The [bubbles](recipes/README.md#-bubbles), [slanted](recipes/README.md#-slanted) and [minimal](recipes/README.md#-minimal) recipes are complete lines in three of these styles.

## 🧰 Core segments

`require('seamline.segments')` provides factories that return ordinary segment specifications.
Their options are merged over the defaults, lists such as `on` are replaced whole, and any segment field can be overridden: `S.git { throttle = 2000, priority = 40 }`.

| Segment | Shows | Options | Notes |
|---|---|---|---|
| `mode` | The mode's name, coloured per mode | `names`, `colors`, `fg` | Priority 100. |
| `cwd` | The window's working directory | | Folders abbreviate, then drop behind `…`, as width runs out. Keyed by directory, so it follows even a change of directory made under `noautocmd`. |
| `file` | The buffer's name | `modified` (` [+]`), `readonly` (` [RO]`), `noname` | Shortens like `cwd`. |
| `git` | The branch, or `HEAD detached at <sha>` | `icon` | Async, shared per directory, hidden outside a repository; variants with and without the name; priority 20. |
| `diagnostics` | Counts per severity, coloured by the `Diagnostic*` groups | `labels` | Counts are clickable through handlers named `errors`, `warnings`, `info` and `hints`. |
| `lsp` | Language server progress, one message per task, with a spinner | `frames`, `linger` (1000 ms) | A task shows from its first report to its end; the spinner ticks only while one runs. |
| `search` | Current and total matches | | Current window only. |
| `macro` | The register being recorded | | Hidden unless recording. |
| `showcmd` | `%S` in a 10-cell slot | | Needs `showcmdloc=statusline`. |
| `cursor` | Line and column, and the selection's size in Visual mode | | A 10-cell slot. |
| `percent` | `%p` | | Four cells. |

Their sources in `lua/seamline/segments/` double as examples of the features above.

## 🍳 Recipes

[`recipes/`](recipes/README.md) holds ready-made lines and segments, each shown in [its own README](recipes/README.md) at several widths and in each of its variants.
Use them as they are, compose them into a line of your own, or copy one and adapt it.
They are examples rather than API: tested, but not covered by semantic versioning, so copy a recipe into your configuration when you want it to stay as it is.

| Line | Look |
|---|---|
| [Powerline](recipes/README.md#-powerline) ([source](recipes/lines/powerline.lua)) | Chevrons, with a dimmed line for inactive windows. |
| [Bubbles](recipes/README.md#-bubbles) ([source](recipes/lines/bubbles.lua)) | Rounded segments with rounded edges, floating on the editor's background. |
| [Slanted](recipes/README.md#-slanted) ([source](recipes/lines/slanted.lua)) | Diagonal transitions. |
| [Minimal](recipes/README.md#-minimal) ([source](recipes/lines/minimal.lua)) | Coloured text on the fill, without glyphs or backgrounds. |
| [Global](recipes/README.md#-global) ([source](recipes/lines/global.lua)) | A dense line for `laststatus=3`. |
| [Special windows](recipes/README.md#-special-windows) ([source](recipes/lines/special.lua)) | File trees, oil.nvim, quickfix and location lists, terminals and help. |

| Segment | Shows | Demonstrates |
|---|---|---|
| [Encoding](recipes/README.md#-encoding) ([source](recipes/segments/encoding.lua)) | Unusual encodings and line endings | Hiding by returning `nil` |
| [Filetype](recipes/README.md#️-filetype) ([source](recipes/segments/filetype.lua)) | The filetype with its devicon | An optional plugin, chunk colours, variants |
| [Indent](recipes/README.md#-indent) ([source](recipes/segments/indent.lua)) | Spaces or tabs and their width | `OptionSet` triggers |
| [Options](recipes/README.md#-options) ([source](recipes/segments/options.lua)) | `spell`, `wrap` and `list` flags | Window scope |
| [LSP clients](recipes/README.md#-lsp-clients) ([source](recipes/segments/lsp_clients.lua)) | Attached language servers | Three variants |
| [Git status](recipes/README.md#-git-status) ([source](recipes/segments/git_status.lua)) | Staged, modified and untracked files | An async provider shared per directory with `key` |
| [Gitsigns](recipes/README.md#-gitsigns) ([source](recipes/segments/gitsigns.lua)) | Lines added, changed and removed | A `User` event whose `target` picks the buffer |
| [Words](recipes/README.md#-words) ([source](recipes/segments/words.lua)) | Words in prose buffers | `throttle` |
| [Scrollbar](recipes/README.md#-scrollbar) ([source](recipes/segments/scrollbar.lua)) | Position in the buffer as a block | Cursor events |
| [Clock](recipes/README.md#-clock) ([source](recipes/segments/clock.lua)) | The time | A function `every` |
| [Remote](recipes/README.md#️-remote) ([source](recipes/segments/remote.lua)) | The host over SSH | A constant, `on = {}` |
| [Lazy updates](recipes/README.md#-lazy-updates) ([source](recipes/segments/lazy_updates.lua)) | Pending plugin updates | Refresh on another plugin's events |
| [Compact mode](recipes/README.md#-compact-mode) ([source](recipes/segments/mode_compact.lua)) | The mode, or its first letter | Adapting a core segment |

<a href="recipes/README.md"><img src="recipes/images/lines/bubbles.svg" alt="The bubbles line recipe at 110, 80 and 52 columns" width="100%"></a>

## ⚡ Performance

The function `'statusline'` evaluates runs for every window on every redraw, so seamline keeps it to reading caches, laying out and concatenating.
A redraw that finds every displayed value unchanged returns the string it built last time; one where only slots changed re-renders just those slots; and a full draw reuses the `fit` results and transitions of earlier draws.

The budgets, for a line of 15 core segments, and the medians `make bench` measured on Neovim 0.12.7 with an Intel Xeon Platinum 8375C:

| Operation | Budget | Median |
|---|---:|---:|
| Nothing changed | 5 µs | 3.7 µs |
| Only a slot changed | 10 µs | 8.5 µs |
| Full draw from cached values | 50 µs | 40.6 µs |

Every change to the draw path reports `make bench-compare` against its base before it is merged.

## 🩺 Troubleshooting

- **Colours look wrong or flat:** enable `termguicolors`.
- **Boxes or question marks instead of chevrons:** the terminal font lacks the powerline glyphs; use a [Nerd Font](https://www.nerdfonts.com), or transitions from glyphs your font has.
- **A segment does not show:** `:checkhealth seamline` lists the errors segments raised; a provider that returns `nil` hides its segment by design.
- **A segment shows stale data:** its `on` events do not cover everything its value depends on; add the missing events, or call `require('seamline').invalidate(name)` from where the data changes.
- **Quickfix windows draw their own line:** set `override_local = true`.

## 🧪 Development

| Command | Does |
|---|---|
| `make test` | Runs the test suite with [mini.test](https://github.com/nvim-mini/mini.test), one Neovim per file; `FILES=<file>` runs one file, `SEED=<n>` reproduces a property-test failure. |
| `make bench` | Measures the draw path and fails when a median exceeds its budget. |
| `make bench-compare BASE=<ref>` | Compares the benchmarks with another revision. |
| `make screenshots` | Redraws the images in `docs/images/` from `scripts/screenshots.lua`. |
| `make format`, `make typecheck` | Formats with StyLua; type-checks with lua-language-server. |

`docs/design.md` is the design and the source of truth for behaviour, and `AGENTS.md` describes the conventions; commits follow [Conventional Commits](https://www.conventionalcommits.org).
Issues and pull requests are welcome.

## 📄 License

[Apache 2.0](LICENSE).
