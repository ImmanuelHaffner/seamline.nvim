# seamline.nvim design

Status: draft, 2026-12-01.

## Goals

seamline.nvim renders Neovim's statusline from *segments* arranged in left-flush, centred and right-flush groups.
It guarantees that transitions between segments are coloured from the neighbours that are actually drawn, however segments appear, disappear or shrink.
Around that guarantee it provides:

- Declarative segments that are easy to add, order and colour.
- Optional segments: a segment that renders nothing takes no space and no transition.
- Segments that adapt to the space they are given, through variants or a fit function.
- A deterministic, priority-driven choice of what to shrink and what to hide when space is short.
- Refresh on autocmd events (including `User` patterns) and on timers.
- Caching by scope, so a segment's data is recomputed only when its inputs change.
- Debouncing, throttling and async providers.
- Mouse clicks on segments, or on parts of them.
- A small library of core segments to compose lines from.
- A draw path that does no work beyond reading caches, laying out and concatenating.

Non-goals for now: tabline, winbar and statuscolumn (the pipeline is meant to serve them later), built-in themes, and segments for third-party plugins, which belong in the user's configuration.

## Concepts

A **segment** is a named, reusable unit with a provider, a renderer, colours, triggers and priorities.
A segment has two halves:

- The **provider** produces a *value*: the data the segment shows, such as a branch name, a path, or a list of LSP messages.
  It is the expensive half; its result is cached, and it may be asynchronous.
- The **renderer** turns the value into *content* for a given width.
  It is the cheap half: synchronous, pure, and called on the draw path whenever the layout needs it.

This split is what lets a segment be re-laid out at any width without re-running its provider, and lets an async segment be drawn at any moment from the value it last delivered.

A **line** is an arrangement of segments in three groups, `left`, `center` and `right`, any of which may be empty; an entry names a segment and may override how this line draws it (see **Per-line overrides**).
Several lines can be configured; the first whose `when` predicate accepts the window is drawn, which covers inactive windows and special buffers such as file trees.

```lua
local S = require'seamline.segments'
require'seamline'.setup{
    fill = 'StatusLine',                        -- default for every line, see **Line specification**
    segments = {
        mode = {
            scope = 'global',
            on = 'ModeChanged',
            provider = function(ctx) return mode_name() end,
            render = function(name) return ' ' .. name end,
            hl = function(name) return { fg = c.gray, bg = mode_color(name), bold = true } end,
            priority = 100,
        },
        cwd = {
            scope = 'win',                      -- :lcd makes the cwd per window
            key = function(ctx) return ctx.cwd end,  -- follows even a cd that fires no DirChanged
            on = 'DirChanged',
            provider = function(ctx) return ctx.cwd end,
            fit = function(path, ctx, width)    -- adaptive: as much of the path as fits
                return '  ' .. shorten_path(path, width - 3)
            end,
            priority = 90,
            shrink = 30,                        -- give up width before priority-30 segments are hidden
        },
        git = {
            scope = 'win',
            key = function(ctx) return ctx.cwd end,  -- one value per directory, shared by its windows
            on = { 'DirChanged', 'FocusGained', { 'User', pattern = 'GitHead' } },
            throttle = 5000,
            async = true,
            provider = function(ctx, done) return git_branch(ctx.cwd, done) end,
            render = function(branch)           -- variants, longest first
                return { variants = { '  ' .. branch .. ' ', '  ' } }
            end,
            hl = { fg = c.light_orange, bg = c.gray },
            priority = 20,
        },
        cursor = S.cursor{ priority = 60 },     -- from the core library, see **Core segments**
    },
    lines = {
        { when = function(ctx) return ctx.filetype == 'neo-tree' end, left = { 'cwd' }, right = { { 'git', priority = 95 } } },
        {
            left = { 'remote', 'cwd', 'mode', 'lsp' },
            center = { 'macro' },
            right = { 'git', 'search', 'cursor', 'percent' },
        },
    },
}
```

### Groups

`left` is flush with the left edge and `right` with the right edge; the gaps between groups are drawn in the line's `fill`.
Neovim's own `%=` centres a middle group in the gap between its neighbours, not on the window: with 20 cells on the left and 1 on the right, a 3-cell middle in a 60-column line starts at column 38 rather than 28.
Because seamline knows every width once layout is done, it centres `center` on the window by padding the gaps explicitly (`centering = 'window'`, the default).
When one side reaches past its half of the line, it falls back to centring in the gap, as `%=` does (`centering = 'gap'` selects that behaviour always).
Layout never sheds a segment to keep `center` on the window's axis: hiding content for symmetry would make a segment disappear before its priority is reached.

### Line specification

| Field | Meaning |
|---|---|
| `when` | `fun(ctx): boolean` over the draw context; a line without one accepts every window, so it belongs last. |
| `left`, `center`, `right` | Lists of line entries: segment names, or tables that override fields, see **Per-line overrides**. |
| `fill` | Colour of the gaps: `#rrggbb`, or the name of a highlight group whose visible background is taken; default `'StatusLine'`. |
| `edges` | Whether the line's outer edges transition against `fill`; default `false`. |
| `transitions` | Glyphs for the `left`, `right` and `same` boundaries, see **Transitions**; a table given here replaces the default whole, so it must set `left` and `right`, while `same` stays optional. |
| `centering` | `'window'` (default) or `'gap'`, as above. |
| `terminators` | Glyphs that end a group whatever it currently shows, per group and end, see **Terminators** under **Transitions**; a table given here replaces the inherited one whole, and the default is none. |

Every field except `when` and the groups defaults to the field of the same name in `setup`, so a configuration sets its look once and a special line overrides only what differs.
`setup` additionally takes `segments`, `lines` and `override_local` (see **Draw**).

### Per-line overrides

A line entry is a segment name or a table `{ name, hl = …, priority = …, shrink = …, transition = …, on_click = … }`, whose fields are merged over the segment's for that line only.
Only fields that rendering, layout and clicks read can be overridden; the fields that define the value — `provider`, `scope`, `on`, `every`, `async` and the rest — belong to the segment, and setup rejects them in a line entry.
Every line that names a segment therefore shares its cached value, so a segment drawn in three lines still runs its provider once per key.
An entry that overrides `priority` without `shrink` keeps the segment's `shrink` if the segment sets one, and otherwise shrinks at the new `priority`, just as `shrink` defaults to `priority` on the segment; either way the line's `shrink` must not exceed its `priority`.

The common uses are a muted look for inactive windows under `laststatus=2`, and a different importance in a special line:

```lua
local dim = { fg = c.gray2, bg = c.gray3, force = true }   -- force: also over chunks' own colours
lines = {
    { when = function(ctx) return ctx.filetype == 'neo-tree' end,
      left = { 'cwd' }, right = { { 'git', priority = 95 } } },
    { when = function(ctx) return not ctx.active end,
      left = { { 'cwd', hl = dim } }, right = { { 'git', hl = dim } } },
    { left = { 'mode', 'cwd' }, right = { 'git', 'cursor' } },
}
```

## Segment specification

| Field | Meaning |
|---|---|
| `provider` | `fun(ctx): value`; with `async = true`, `fun(ctx, done): handle?`, see **Async providers**. `ctx` is the scope context, see **Contexts**. |
| `render` | `fun(value, ctx): Content?` for a fixed segment or one with variants; defaults to the identity. |
| `fit` | `fun(value, ctx, width): Content?` for an adaptive segment, instead of `render`. |
| `placeholder` | Content shown by an async segment before its first value; default hidden. |
| `timeout` | Milliseconds an async run may take, default 10000. |
| `retries` | Further attempts after a failed async run, default 2, see **Failure and retries**. |
| `retry_delay` | Milliseconds before the first retry, default 1000, doubled for each further one. |
| `hl` | Base style `{ fg, bg, bold, italic, … }`, or `fun(value, ctx)` returning one, evaluated whenever a value is stored, see **Styles**. Colours are `#rrggbb` or the name of a highlight group, whose `fg` or `bg` is taken. |
| `scope` | `'global'`, `'tab'`, `'win'` or `'buf'` (default): what the value may depend on, and by default the key it is cached under. |
| `key` | `fun(ctx)` returning a string or number, deriving the cache key from the scope context, see **Cache keys**. |
| `on` | Events that invalidate the value: a name, a list, or entries `{ event, pattern = …, target = fun(args): key? }`; see **Scheduling** for the default targets. |
| `every` | Milliseconds between timed invalidations, a positive integer, or `fun(value): ms?` evaluated after each stored value, see **Scheduling**. |
| `debounce`, `throttle` | Milliseconds; rate limits on invalidation, see **Scheduling**. |
| `priority` | Integer, default 50: the level at which the segment is hidden, see **Priorities**. |
| `shrink` | Integer, default `priority`, at most `priority`: the level at which the segment gives up width above its minimum. |
| `transition` | Overrides the line's transition at this segment's owned boundary, see **Transitions**. |
| `width`, `align` | Opt-in: a constant width in cells, padded on the right (or on the left with `align = 'right'`), see **Slots**. |
| `on_click` | `fun(value, ctx, click)` making the whole segment clickable, or a table of named handlers that chunks select, see **Clicks**. |

A segment with neither `on` nor `every` is **volatile**: its provider runs on every draw, and unless it is a slot, a line containing it skips the draw memo (see **Draw**).
Volatility is an escape hatch for data that changes without any event to announce it, and is rarely needed.
The cursor position, the obvious candidate, is not volatile: it declares `scope = 'win'` and `on = { 'CursorMoved', 'CursorMovedI', 'ModeChanged' }`, which is what the core `cursor` segment does (see **Core segments**).
The opposite is a **constant** segment, which sets `on = {}`: its value is computed once per key and never invalidated.
That suits content Neovim evaluates itself whenever it draws, such as `%p` or `%S`, which changes on screen without seamline drawing anything.

A value of `nil` or `false` hides the segment, and so does content that is `nil`, `false`, `''`, or a list whose chunks are all empty.
Visibility is therefore part of the cached result, and there is no separate `condition` that would run on every draw.

**Content** is what `render` and `fit` return:

- A string: plain text.
  `%` is escaped, so text never needs `%%`.
- A list of chunks, `{ text, fg = …, bold = … }`: styles merged over the segment's `hl`, so a chunk that sets only `fg` keeps the segment's background.
  A plain string in the list is a chunk without a style of its own, and a single chunk is still wrapped in a list, which keeps a styled chunk from being mistaken for content with stray fields.
  A chunk `{ raw = '%S', width = 10 }` passes a statusline item through unescaped, and a chunk `{ text, click = 'name' }` is clickable through the segment's handler of that name.
- `{ variants = { Content, … } }`, from `render` only: alternatives, listed longest first; seamline orders them by width anyway, so a variant listed out of order cannot break monotonicity, and hidden variants are dropped.

### Styles

Colour lives in two places.
A segment's `hl` is its **base style**, and each chunk of its content is drawn in the base style with the chunk's own fields merged over it.
A segment that colours parts of its text therefore sets the background once in `hl` and only foregrounds in its chunks:

```lua
diagnostics = {
    on = 'DiagnosticChanged',
    provider = function(ctx) return vim.diagnostic.count(ctx.buf) end,
    render = function(counts)               -- no diagnostics: {} hides the segment
        local chunks = {}
        for severity, label in ipairs{ 'E', 'W', 'I' } do
            if counts[severity] then
                table.insert(chunks, { ' ' .. label .. counts[severity], fg = severity_color[severity] })
            end
        end
        return chunks
    end,
    hl = { bg = c.gray3 },
},
```

The provider returns data and never styling: its value is shared by every line that shows the segment, and those lines may style it differently, so colour is applied by `render` and `fit`, which run per line.
`hl` remains necessary for three reasons:

- It styles content returned as a plain string, the common case.
- It is where a per-line override restyles a segment without touching its renderer.
- It supplies the background that transitions are coloured against wherever a chunk sets none.

Chunks may set any field, background included.
Transitions read the background at the segment's edges — that of its first chunk at its left boundary, and of its last at its right — so a segment whose chunks change background still meets its neighbours seamlessly.
A style without a background, in `hl` or in a chunk, inherits the line's `fill`, and one without a foreground takes the foreground of the `fill` group, or of `StatusLine` when `fill` is a literal colour.
Every group seamline draws thus sets both colours and `nocombine`, so the window's own `StatusLine` or `StatusLineNC` never shows through a segment, a transition or a gap: what the configuration says is what every window draws, and an inactive window looks different only through a line chosen for it.

`hl` as a function receives the value and the scope context and is evaluated once whenever a value is stored, so a colour may depend on the data, such as the mode or an error count, without running on every draw; the draw memo compares cached backgrounds rather than calling functions.
A per-line `hl` replaces only the base style, so chunks keep their own colours; `hl = { …, force = true }` is merged over every chunk instead, which is what dimming an inactive window needs.
`force` is accepted only in a line entry's `hl`, the one place where a style meets chunks it did not choose.

### Fixed, variant and adaptive segments

A segment responds to width in one of three ways:

- **Fixed**: `render` returns plain content; the segment is shown whole or hidden.
- **Variants**: `render` returns a list of alternatives; the segment is shown in one of them or hidden.
- **Adaptive**: `fit(value, ctx, width)` returns the widest content no wider than `width`, or its narrowest content when nothing fits.
  The segment can take any width between its minimum and its natural width.

Internally all three are one mechanism.
A segment's *natural* width is that of `fit(value, ctx, ∞)` and its *minimum* that of `fit(value, ctx, 0)`; a fixed segment has one width, and a variant segment's `fit` picks the longest variant that fits.
∞ is passed as the largest 32-bit integer rather than `math.huge`, so a `fit` may do integer arithmetic on its width and pass it to `string.sub`, which in LuaJIT treats `math.huge` as an empty range.
`fit` must be pure, cheap, and monotone — a wider target never yields narrower content — because layout calls it on the draw path and relies on that ordering.
An adaptive segment that renders at its natural width must render at every narrower one, returning its narrowest content rather than nothing; returning nothing there is an error, since hiding is what `priority` decides.
`fit` results are memoised per entry and width, before the segment's `hl` is applied, so lines that override `hl` share them.

### Slots

A segment that declares `width = n` is a **slot**: it is always drawn exactly `n` cells wide, whatever its value.
Its content is wrapped in a statusline group, `%-n.n(…%)`, so Neovim pads shorter content on the right and truncates longer content from the left, marked with `<`; `align = 'right'` uses `%n.n(…%)` to pad on the left instead.
The padding is drawn in the style of the chunk beside it, so the colours at a slot's edges are those of its first and last chunks however short its content is.
Because the group sizes itself when Neovim draws it, a slot may hold raw items whose width seamline cannot know, such as `%S` or `%l`, without declaring their widths.

For layout a slot is a fixed segment of width `n`: it has no slack, so setup rejects `fit` and `shrink` alongside `width`, a `render` that returns variants for a slot is an error, and a slot is shown whole or hidden at its `priority`.
A change of value can still hide or show it, through a `nil` value or empty content, and can change the colours at its edges through a chunk style or an `hl` function; those are the two things the draw memo checks before reusing a layout around a slot (see **Draw**).

Slots are opt-in because the reserved width is spent whether used or not: a cursor position at `1,1` still takes its ten cells.
They suit small segments that change often — the cursor position, showcmd, a spinner — where re-rendering a few cells instead of laying out the whole line is worth the space.

### Contexts

Two kinds of context exist, and keeping them apart is what makes caching by scope sound.

- The **draw context** describes the statusline being drawn: window, buffer, tab, cwd, filetype, buftype, `active`, and the width budget.
  Only a line's `when` receives it.
- The **scope context** describes one cache key, and is what `provider`, `key`, `render`, `fit`, `hl` and click handlers receive.

| Scope | Scope context |
|---|---|
| `global` | `cwd` (the global one) |
| `tab` | `tab`, `cwd` (the tab's) |
| `win` | `win`, `tab`, `cwd` (the window's, honouring `:lcd`) |
| `buf` | `buf`, `name`, `filetype`, `buftype` |

A segment function sees only what its value may depend on, so a buffer-scoped provider cannot cache something window-dependent under a buffer key by accident.
A value that depends on editor state outside its context — the mode, a register, a global variable — must name events in `on` that cover that state.
The scope context is built from live editor state each time it is needed, and never copied from an earlier draw; **Async providers** explains why that matters.

### Cache keys

By default an entry's key is its scope key: the window, buffer or tab ID, or nothing for `global`.
Some values are shared more widely than their scope suggests: every window whose cwd lies in the same repository shows the same branch.
Keyed by window, `git` would run once per window, and a window opened in a known repository would show no branch until its own run finished, so its line would reflow a moment after the window appears.

`key = fun(ctx)` derives the key from the scope context instead; `key = function(ctx) return ctx.cwd end` makes `git` run once per directory, and a new window in a known directory is drawn with its branch at once.
The scope still decides what `ctx` contains, so a key can only combine inputs the value may depend on.
`key` runs on every draw, because a window's key changes with its inputs (`:lcd` moves the window to another entry), so it must be cheap and pure.

The alternative, leaving sharing to providers that cache internally, was rejected: seamline would still see one entry per window, so a new window would still start empty, and every provider would have to reimplement the deduplication of runs in flight.

## Pipeline

Work is split between a **refresh** side, driven by events and timers, and the **draw** side, which runs when Neovim evaluates the statusline.

```mermaid
flowchart TD
  E[Events / timers] --> R[Rate limit]
  R --> I[Mark value stale]
  I -->|sync| S[Schedule redrawstatus]
  I -->|async, displayed| A[Start run]
  A --> V[Store value] --> S
  D[Draw: pick line] --> C{Value fresh?}
  C -->|yes| L[Layout: fit + shed + refill]
  C -->|sync, stale| P[Run provider, store] --> L
  C -->|async, stale, idle| Q[Schedule run, keep old value] --> L
  Q -.-> A
  L --> T[Transitions]
  T --> O[Concatenate]
```

### Setup and reload

`setup` may be called any number of times, and every call after the first behaves exactly like the first: it tears down everything the previous call created and builds afresh from the new configuration.
That makes reloading a configuration during development, or switching between configurations, safe and predictable.

Teardown removes, in order:

1. Every autocmd, all of which live in one augroup that is cleared.
2. Every timer, including pending debounce, throttle and retry timers.
3. Every async run in flight, through its cancel handle; a late `done` from one is ignored.
4. Every cache entry, memo, display record and click handler id.
5. Every highlight group seamline defined, through the pool described in **Highlights**.

It then sets `statusline` again and requests a redraw of every statusline, so the new configuration is on screen at once.
A `setup` that fails validation changes nothing: the error is reported, and the previous configuration keeps running.
Validation rejects unknown fields, so a misspelt field is never silently ignored, requires numeric fields to be non-negative integers, and reports every error it finds at once, each prefixed with the path of the field at fault, such as `segments.cwd.shrink: must not exceed priority (30)`.

### Draw

`setup` sets `statusline` to `%!v:lua.require'seamline'.draw()`.
For each window, `draw` builds the draw context from `g:statusline_winid`, with the width budget `columns` under `laststatus=3` and the window width otherwise, then:

1. Picks the first line whose `when` accepts the context; a `when` that raises an error counts as `false`, so the next line is tried, and when no line accepts, the statusline is empty.
   Predicates must be cheap and side-effect free.
2. Looks up each segment's entry under its key — the scope key derived from the draw context, or `key` of the scope context — and records the entry as displayed (see **Async providers**).
   A fresh value is used as is.
   A stale synchronous value is recomputed and stored.
   A stale or empty asynchronous entry with no run in flight has a run scheduled, and the draw proceeds with whatever value the entry holds.
3. Runs layout and transitions.
4. Concatenates and returns.

Windows that set their own `statusline` override the global value: the quickfix ftplugin does, and so do some terminal setups and plugins that draw their own line.
seamline leaves them alone by default.
With `override_local = true` in `setup`, it sets `g:qf_disable_statusline` and clears any window-local value other than its own, in the windows open at setup and after every `BufWinEnter`, `FileType` and `TermOpen`, so those windows are drawn by seamline too and lines can match them with `when`.
A later `setup` restores `g:qf_disable_statusline` to what it was before.

The finished string is memoised per drawn statusline — per window, or a single one under `laststatus=3` — together with the chosen line, `active`, the budget, and the identity and *version* of every entry the line displays.
A draw that picks the same line under the same `active` and budget, resolves its segments to the same entries, and finds every one of their versions unchanged, returns the string as it is.
Comparing identities, not only versions, is what catches a window that switched buffers or a `key` that moved: the line and every version may be unchanged while the entries are different ones.
A hit therefore costs the `when` predicates, each segment's key, and one comparison per displayed entry; because versions belong to entries, a change to one window's entries leaves the other windows' memos valid.

The memo also keeps the string split at its slots, with each slot's visibility and the colours at its edges.
When every changed version belongs to a slot, the draw re-renders only those slots and splices them into the stored string, provided each is still visible and keeps the colours at its edges, foreground as well as background, since a `same` transition inks with its owner's foreground; otherwise it falls back to a full layout.
Those two conditions are checked rather than assumed because either one changes the transitions around the slot, while a change of width cannot happen by construction.
A volatile slot takes part in the same way: its provider runs on every draw, and only its cells are re-rendered.
A line containing volatile segments that are not slots skips the memo, and `ColorScheme` drops every memo, because the strings name highlight groups whose colours were resolved from the old scheme.
A draw in which a segment failed is not memoised either, so the failing segment is tried again on the next draw rather than staying hidden until an event arrives.

**Invariant:** the draw path never spawns processes, performs I/O, creates highlight groups outside the cache, or runs a provider whose value is fresh.
Its only side effects are recording which entries it displays and, for an async entry it finds stale or empty and idle, scheduling a run with `vim.schedule`.
Synchronous providers are expected to be cheap; anything slow is async.

Everything seamline calls on the draw path — synchronous providers, `key`, `render`, `fit`, `hl` and `when` — runs while Neovim evaluates the statusline, where changing editor state is unsafe, so it must only read: no switching buffers or windows, no setting options or highlights, no commands with side effects.
Anything that must change state belongs in an async provider or a `vim.schedule` callback.

### Cache

An entry holds the value, a `stale` flag, the run state of an async provider, and the memoised `fit` results with their display widths.
Widths come from `nvim_strwidth` for text chunks; a raw chunk uses its declared `width`, or is measured once with `nvim_eval_statusline` when it declares none.
A raw chunk whose width changes without invalidating its segment, such as `%S`, must declare `width` as a reservation, or sit in a slot, whose group absorbs the difference.

Storing a value clears the entry's `fit` memo and bumps the entry's version, which is what the draw memo compares.
Marking a synchronous value stale bumps the version too, because the next draw must recompute that value; marking an async value stale does not, because what the line shows does not change until a new value is stored.
Entries are dropped on `WinClosed`, `BufWipeout` and `TabClosed`.
Entries under a custom `key` belong to no window or buffer, so each segment keeps at most 64 of them, dropping the least recently displayed.

A full draw that misses the memo reuses what earlier draws worked out, so it costs little more than the layout of what changed.
Alongside the `fit` memo, an entry keeps, for each line entry that draws it, the style it is drawn in and, at each width it was drawn at, its segment text and the colours at its edges; all of it goes with the `fit` memo when a value is stored.
Each line keeps its transitions by the pair of edges they join, so a segment whose new value meets its neighbours in the same colours needs no transition resolved again.
Both name highlight groups, so both are dropped whenever a pooled group may draw differently: on `ColorScheme`, and when a collection frees names (see **Highlights**).

### Scheduling

An `on` event marks entries of the segment stale: by default the entries its event concerns, or those named by the event's `target = fun(args)`, which maps the autocmd arguments to one key, or to `nil` for all.
The default target depends on the event, not merely on `args.buf`, because Neovim sets `args.buf` to the current buffer for events that concern no buffer, such as `FocusGained`, `ModeChanged`, `User` and `VimResized`; targeting it would refresh one buffer's value after an event that affects all of them.

- Buffer events target `args.buf` for a `buf`-scoped segment: `BufAdd`, `BufDelete`, `BufEnter`, `BufFilePost`, `BufLeave`, `BufModifiedSet`, `BufNewFile`, `BufReadPost`, `BufWinEnter`, `BufWinLeave`, `BufWritePost`, `FileChangedShellPost`, `FileType`, `InsertEnter`, `InsertLeave`, `TextChanged`, `TextChangedI`, `TextChangedP`, `DiagnosticChanged`, `LspAttach` and `LspDetach`.
- Cursor events (`CursorMoved`, `CursorMovedI`) target the current window for a `win`-scoped segment, and the current buffer for a `buf`-scoped one, since the cursor that moved is in that window and buffer.
- Every other event, and every event of a segment with a custom `key`, invalidates all of the segment's entries.

A target that raises an error is reported like a provider error, and the event invalidates all of the segment's entries.
Marking an entry that is already stale changes nothing.

Setup rejects an event name Neovim does not know, which `exists('##<event>')` decides; `User` patterns are free-form.

`every` timers share one `vim.uv` timer per distinct interval.
A function `every` is evaluated after each value its entry stores, and its result sets the entry's interval until the next store; `nil` stops the timer.
That lets a segment tick only while its data says it is busy: an LSP progress segment returns 100 while progress messages exist and `nil` once they are gone.
A function `every` that raises, or returns anything but a positive integer or `nil`, is reported like a provider error and stops the entry's timer.
Timer invalidations follow the hybrid start like any other, so a timer never runs the provider of an entry nothing displays.

Rate limits apply to invalidation, not to drawing, and keep their state per target key, with invalidations of all entries in a bucket of their own:

- `debounce = ms` applies an invalidation once no further one has arrived for `ms`.
- `throttle = ms` applies the first invalidation immediately and collapses any others within `ms` into one applied when the period ends.
  That trailing invalidation opens a period of its own, so no two applied invalidations are less than `ms` apart.

A segment sets at most one of the two, since a debounced throttle has no single meaning.

Per-key state is what keeps rate limiting from losing invalidations.
Take a buffer-scoped `diagnostics` segment with `on = 'DiagnosticChanged'` and `debounce = 300`.
While the user types in buffer A, its language server republishes A's diagnostics at every pause, and meanwhile a workspace check publishes new diagnostics for buffer B, visible in a split.
With one timer per segment, A's stream keeps restarting the timer B's update waits on, and when it finally fires only the last invalidation, A's, is applied: B keeps its old counts.
With one timer per key, B is refreshed 300 ms after its update, however busy A is.

Invalidating a synchronous value requests a redraw, which computes the new value.
Invalidating an async value requests none; the run it may start requests one when it stores its result.
Requests within one event-loop tick coalesce into one `redrawstatus`, or `redrawstatus!` when an invalidated entry may be displayed in a window other than the current one, that is, any entry but a `win` entry of the current window, and windows have their own statuslines.
`seamline.invalidate(name, key?)` exposes the same path to other plugins and to `User` autocmds; `key` is the entry's key, such as a buffer number for a `buf`-scoped segment, and without it every entry of the segment is invalidated.

### Async providers

An async provider is called as `provider(ctx, done)` and delivers by calling `done(value)` once, or `done(nil, err)` on failure.
`done` may be called from a fast-event context such as a `vim.system` callback; seamline schedules the store onto the main loop.
The provider may return a handle — an object with a `kill` method, as `vim.system` returns, or a function — that seamline calls to cancel the run.

```mermaid
stateDiagram-v2
  [*] --> Empty
  Empty --> Running: drawn
  Fresh --> Running: invalidated, displayed
  Fresh --> Stale: invalidated, not displayed
  Stale --> Running: drawn
  Running --> Fresh: done
  Running --> Running: done, invalidated meanwhile, displayed
  Running --> Stale: done, invalidated meanwhile, not displayed
  Running --> Backoff: failed, retries left
  Backoff --> Running: delay over or invalidated
  Backoff --> Stale: delay over, not displayed
  Running --> Failed: failed, no retries left
  Failed --> Running: invalidated, displayed
  Failed --> Stale: invalidated, not displayed
```

**Displayed entries.**
An entry is *displayed* while the line chosen by the latest draw of some statusline contains its segment, whether or not layout then hid it: the value decides the segment's visibility and width, so it must stay current even while it does not fit.
Every drawn statusline keeps a record of the entries it displays — one record per window, or a single one under `laststatus=3`, where only the current window's statusline is drawn.
A draw that misses the memo replaces its record; a memo hit leaves it as it is, since the line and its entries are unchanged.
Records are dropped on `WinClosed`.

**When runs start.**
Runs start from one of two places, whichever comes first:

- **On invalidation, if the entry is displayed.**
  The autocmd or timer callback that marks the entry stale starts the run at once, outside any draw.
  This is the common path: a value on screen refreshes as soon as its inputs change, with no redraw needed to set the run off.
- **On draw, if the entry is stale or empty and no run is in flight or waiting to be retried.**
  The draw schedules the run with `vim.schedule`, since starting processes during statusline evaluation would break the draw-path invariant.
  This covers an entry's first appearance, and an entry that was invalidated while nothing displayed it: the buffer-scoped value of a buffer that was hidden, or under `laststatus=3` the value of a window that was not current.

An invalidation of an entry that nothing displays only marks it stale.
An event that invalidates every entry of a segment, such as `FocusGained` for forty buffer-scoped entries, therefore runs the provider only for the few on screen, and the rest catch up when they are first drawn again.
Rate limits sit before invalidation, so they bound runs as well.
Synchronous providers do not take part: they are cheap by contract and always run from the draw that needs them.

**The context of a run.**
A run receives the scope context of its entry, built from the scope key and live editor state at the moment the run starts.
Reusing the context of the last draw instead would be wrong in exactly the cases that matter, because the events that invalidate a value are usually the ones that change its inputs.
After `DirChanged`, the last draw's `cwd` is the directory just left: a git run started from it would report the old repository's branch, and since no invalidation arrives during that run, the entry would be marked fresh and the wrong branch would stay on screen until some unrelated event.
The same holds for the draw-time path: the scheduled run builds its context when it starts, not when the draw scheduled it.
An entry under a custom `key` has no scope key of its own, so its run takes the context of a statusline that displays it, and only of one whose context still derives the entry's key.
After `DirChanged` the window's context derives the new directory, so the entry of the old one, though still displayed until the next draw, does not run with it: that would store the new repository's branch under the old directory.
When no displaying statusline derives the key any more, the entry waits, stale, for the next draw that displays it.

**One run at a time.**
An entry has at most one run in flight, and a run waiting to be retried counts as in flight.
An invalidation during a run only records that the run's result is already outdated; it does not start a second run.

**Delivery.**
Each run carries the entry's invalidation count at its start.
Its value is always stored, because it is newer than the value it replaces, even when it is outdated, and the store requests a redraw.
If no invalidation arrived during the run, the entry becomes fresh.
Otherwise it stays stale, and the next run starts at once if the entry is still displayed, or waits for the next draw that displays it.
Under a steady stream of invalidations the line therefore shows successively newer values instead of starving.

**Drawing before a result.**
A draw never waits.
An entry that has a value is drawn from it, stale or not; an entry without one shows `placeholder`, or nothing.
Re-laying out a segment at another width, after a resize or because a neighbour appeared, only calls `fit` on the stored value; it neither waits for nor triggers the provider.

**Failure and retries.**
A run fails when the provider calls `done(nil, err)`, raises an error, or exceeds `timeout`, or when the segment's `hl` function fails on the value it delivers; a timed-out run is cancelled through its handle, and a late `done` from it is ignored.
A failure never touches the value on screen: the entry keeps its previous value, or keeps showing `placeholder` or nothing, and the error is recorded.

A failed run is retried up to `retries` times, 2 by default, so an entry gives up after three failed attempts in a row.
The first retry waits `retry_delay`, 1000 ms by default, and each further one twice as long, so the defaults try at 0, 1 and 3 seconds; the delay keeps a provider that fails instantly, such as one whose binary is missing, from spinning.

- **Waiting** is the *Backoff* state: the entry counts as in flight, so neither a draw nor an invalidation starts a parallel run.
- **Retrying** happens when the delay is over, if the entry is still displayed.
  Otherwise it becomes stale, and the next draw that displays it starts again with a full set of attempts.
- **An invalidation** during the wait, or during the failing run itself, means the inputs changed, so the failures so far say little about the next attempt: the wait is cut short, and the next run starts at once with a full set of attempts.
- **Success** resets the count.
- **Giving up** is the *Failed* state, after the last attempt fails: the entry keeps its value and is drawn like a fresh one, and it runs again only on its next invalidation.

A provider that means "nothing to show", such as a branch outside any repository, delivers `nil`, which hides the segment, rather than an error, so it is never retried.
The cancel handle is also called when the entry is dropped and on a new `setup`, both of which discard a pending retry; a run whose result is merely outdated is allowed to finish, since its value is still newer than the one on screen.

## Layout

Layout decides, for every segment of the line, its width or *hidden*, so that the total — segment widths plus the transitions between visible neighbours — fits the budget.
The budget is shared by all three groups, and priorities compare across groups.

### Priorities

A segment can lose width in two ways, each at its own level:

- **Shrinking** gives up its *slack*, the difference between its natural and its minimum width, at its `shrink` level.
- **Hiding** gives up the rest, its remaining width plus the transition it owns, at its `priority` level.

The two fields interact through four rules:

- Lower levels lose first, and layout stops at the first level after which the line fits: everything at higher levels keeps its full width.
- Within one level, all shrinking offered there happens before any segment there is hidden.
- `shrink` defaults to `priority`, so by default a segment keeps its full width until everything less important has shrunk or gone, then shrinks, and hides only if shrinking was not enough.
- `shrink` below `priority` makes a segment give up width early yet stay visible long.
  `shrink` above `priority` could never take effect, because the segment would be hidden first, so setup rejects it.

A fixed segment has no slack, so only its `priority` matters.
A segment with variants has as much slack as the gap between its longest and shortest variant, but gives it up in the steps its variants allow.

### Algorithm

Layout runs in two phases, starting with every visible segment at its natural width.

1. **Shed.**
   Visit levels in ascending order, stopping as soon as the line fits.
   At each level, the remaining deficit, up to their combined slack, is split among the level's shrinkable segments in proportion to their slack, and each is fitted to its reduced target.
   Shares are rounded to cells by largest remainder: each segment gets the whole part of its exact share, and the cells left over go one each to the largest fractional parts, ties to the segment earlier in the line, so the shares add up to exactly what is needed.
   Then the level's segments are hidden one at a time, the one farthest from its group's anchor first (the outer edge for `left` and `right`, the middle for `center`), ties to the segment later in the line, with the deficit recomputed after each, because the set of transitions changes.
2. **Refill.**
   Shedding overshoots: a hidden segment or a coarse variant frees more than needed, and `fit` may return less than its target.
   Visit the levels that lost width in descending order.
   At each, first grow the shrunk segments: the surplus is split in proportion to the width each has lost, rounded as above, and what a coarse segment cannot use is then offered to each in turn, nearest its group's anchor first.
   Then show the hidden ones whose minimum fits the surplus, nearest their group's anchor first, ties to the segment earlier in the line, each at the widest fit the surplus allows.

The result depends only on the values, the budget and the line, so the draw memo applies.
Lines have a few dozen segments at most, and `fit` results are memoised, so a layout costs microseconds and runs only when the memo misses.

The total counts every boundary at the widths layout has chosen so far.
A boundary's width can depend on them, because a segment's content at one width may show another background at its edge than at another, and the boundary then switches between transitions of different lengths, such as `left` and an absent `same`.
Whenever a segment's width changes, layout therefore re-counts the two boundaries beside it, and a refill step that would overflow because of them is undone: a segment being grown keeps its previous width, and one being shown stays at its minimum, which was checked when it was shown.
The total layout computes is thus always the width of the line as drawn.

The line starts with `%<`, so that if a reserved width was underestimated, Neovim truncates rather than overflowing.

### Examples

A line of five segments, with transitions left out of the arithmetic:

| Segment | Group | Responds to width | Natural | Minimum | `shrink` | `priority` |
|---|---|---|---|---|---|---|
| `mode` | left | fixed | 8 | 8 | — | 100 |
| `cwd` | left | adaptive, path forms of 40, 33, 26, 19, 11 | 40 | 11 | 30 | 90 |
| `lsp` | left | adaptive, any width | 30 | 8 | 40 | 40 |
| `git` | right | variants of 12 and 3 | 12 | 3 | 20 | 20 |
| `cursor` | right | fixed | 10 | 10 | — | 60 |

At natural width the line is 100 cells.
The levels, in the order shedding visits them, are 20 (`git` shrinks, then hides), 30 (`cwd` shrinks), 40 (`lsp` shrinks, then hides), 60 (`cursor` hides), 90 (`cwd` hides) and 100 (`mode` hides).

| Budget | What happens | Result |
|---|---|---|
| 95 | Level 20: `git` is asked for 7 cells and drops to its 3-cell icon, freeing 9 of the 5 needed. Refill cannot afford the 9 cells `git` needs to grow back. | `git` icon only, 91 cells |
| 85 | Level 20: `git` shrinks and then hides, freeing 12 of 15. Level 30: `cwd` is asked for 37 and returns its 33-cell form. Refill: `cwd` cannot reach 40 with 4 spare cells, but `git`'s 3-cell minimum fits, so its icon returns. | `cwd` at 33, `git` icon, 84 cells |
| 60 | Level 20: `git` gone, 28 still needed. Level 30: `cwd` is asked for 12 and returns its 11-cell form. `lsp` keeps its full 30 cells, because its level is never reached. | `cwd` at 11, no `git`, 59 cells |

Two variations show what the fields buy:

- **`cwd` with the default `shrink = 90`, budget 60.**
  `git` goes at level 20, then at level 40 `lsp` shrinks to 8 and is hidden, which fits.
  `cwd` keeps its full 40 cells; the line has traded the breadcrumb for the path, ending at 58 cells.
- **`cwd` with `shrink = 40`, sharing a level with `lsp`, budget 74.**
  After `git` goes, 14 cells are needed, split by slack: `cwd` (29 slack) is asked for 8 and `lsp` (22 slack) for 6.
  `cwd` overshoots to its 26-cell form, and refill hands the 6 spare cells to `lsp`, which grows back to 30, filling the budget exactly.
  The coarse segment's overshoot goes to the fine one rather than to the fill.

## Transitions

Transitions are resolved after layout, from the final visible sequence, which is what makes them correct by construction.

The sequence of a line is its visible segments with `fill` items standing in for the gaps between groups.
Each boundary between two adjacent items gets one transition, *owned* by one side: in `left`, a segment owns the boundary after it; in `right`, the boundary before it.
`center` mirrors the sides around its middle, so every transition faces the gap it borders: a boundary between a centre segment and a gap belongs to the segment, in the `right` style on the centre's left and the `left` style on its right, and a boundary between two centre segments belongs to the one nearer the middle, in the `right` style left of the middle and the `left` style right of it.
The middle is that of the centre entries the line lists, whether or not they are visible, so a boundary's owner never depends on what layout hides elsewhere; a boundary with the middle between its two sides, which happens for an even count or when the middle segment is hidden, belongs to its left side, in the `left` style.
The line's edges have no transition unless the line sets `edges = true`, or a terminator for that edge (see **Terminators**), in which case the outer edges transition against `fill`, owned by the segment at the edge and facing outwards: the left edge in the `right` style, the right edge in the `left` style.

A gap can shrink to zero cells when the line is exactly full; its two transitions are then drawn back to back with no fill between them.
That is still coloured correctly, and it means no transition appears or disappears with the width, which layout would otherwise have to anticipate.

A transition is a list of cells, each a glyph and an `ink` side; these are the defaults:

```lua
transitions = {
    left  = { { '\u{e0b0}', ink = 'left' } },    -- powerline arrow pointing right
    right = { { '\u{e0b2}', ink = 'right' } },   -- powerline arrow pointing left
    same  = { { '\u{e0b1}', ink = 'fg' } },      -- thin arrow, for neighbours with equal backgrounds
}
```

A cell is drawn with the inked side's background as its foreground and the other side's background as its background; `ink = 'fg'` uses the owner's foreground over the other side's background, which for `same` is the shared one.
The colours are those a segment visibly shows at the edge facing the boundary, from its first or last chunk as described in **Styles**, with `reverse` honoured.
Multi-cell transitions express shapes such as a centred diagonal, `{ { '🮞', ink = 'right' }, { '🮜', ink = 'left' } }`.
`same` applies when both backgrounds are equal; without it, such a boundary has no transition and no width.
A segment's `transition` field, a list of cells like those above, replaces the line's `left` or `right` at the boundaries it owns whose backgrounds differ; where they are equal, the line's `same` still applies.

Since the owner is found among *visible* items only, a hidden segment never leaves a transition behind, and its neighbours meet directly.

### Terminators

A group's *outer boundaries* are those between its first or last visible segment and a gap or a line edge.
A terminator is a list of cells, like a transition, that replaces the transition at one of them, so a group keeps the same ends however many of its segments are hidden, and a style can shape groups as a whole while the transitions inside them stay those of the line:

```lua
local open, close = { { '\u{e0b6}', ink = 'right' } }, { { '\u{e0b4}', ink = 'left' } }
terminators = {                                 -- pills: every group rounded against its gaps
    left = { right = close },
    center = { left = open, right = close },
    right = { left = open },
}
```

Each group takes `left` and `right`, naming the end of the group, both optional.
The boundary keeps its owner and its colours, since a group's outer boundaries already belong to its own segments: only the cells change.
A terminator takes precedence over the owner's `transition`, but only at the outer boundary; the same segment elsewhere in its group still draws its own.
Where both backgrounds are equal, the line's `same` applies, as for any transition.

The ends against the line's edges, `left.left` and `right.right`, draw even with `edges = false`, since giving one asks for it; the other edge still follows `edges`.
A group with no visible segment has no outer boundaries, so its terminators draw nothing, and layout counts a terminator's cells like those of the transition it replaces.

## Clicks

Neovim makes statusline text clickable with `%N@Func@text%X`: clicking `text` calls `Func(N, clicks, button, mods)`, where `N` is an integer chosen when the line is built.
seamline exposes this through `on_click`, in one of two forms:

- **A function**, `fun(value, ctx, click)`: the whole segment is one click region.
- **A table of named handlers**: only chunks that name one with `click = 'name'` are clickable, so one segment can offer several targets.

```lua
git = {
    -- …
    on_click = function(branch, ctx, click)
        if click.button == 'l' then vim.cmd'Git' end
    end,
},
diagnostics = {
    -- …
    render = function(d)
        return { { ' ' .. d.errors .. ' ', click = 'errors' }, { ' ' .. d.warnings .. ' ', click = 'warnings' } }
    end,
    on_click = {
        errors = function() vim.diagnostic.setqflist{ severity = vim.diagnostic.severity.ERROR } end,
        warnings = function() vim.diagnostic.setqflist{ severity = vim.diagnostic.severity.WARN } end,
    },
},
```

Naming handlers keeps `render` and `fit` pure and their results memoisable: content carries strings, never closures, so a re-render creates no new functions and nothing needs registering on the draw path.

**Dispatch.**
Setup assigns every handler — per segment, per name, and per line that overrides `on_click` — a stable integer id, and the line marks each click region `%<id>@v:lua.SeamlineClick@ … %X`.
`SeamlineClick` is seamline's one global function, which `v:lua` needs to reach Lua; it looks the handler up by id.
The handler receives:

- `value`: the current value of the entry that was clicked.
- `ctx`: that entry's scope context, built live as for an async run.
- `click`: `{ button = 'l'|'r'|'m'|…, clicks = n, shift, ctrl, alt, meta, win }`, the modifiers decoded from Neovim's string into booleans.

The entry follows from the window whose statusline was clicked, taken from `getmousepos().winid`, and the segment's scope; under `laststatus=3`, where only one statusline exists, it is the current window.

**Interaction with the rest of the design.**
Click markers take no width, so layout and slots are unaffected: a slot's group contains the regions of its chunks, and a region for the whole segment encloses the group, so its padding is clickable too.
Transitions are never part of a click region: a region opens after the transition the segment owns and closes before the next one, so a click on a chevron does nothing.
A handler runs on the main loop outside any draw and may do anything, including `seamline.invalidate` to refresh what it changed.
Clicks require `'mouse'` to include the mode the user is in; seamline does not change that option.

## Highlights

Every distinct style — `fg`, `bg` and attributes — maps to one highlight group, created on first use and cached.
A style is identified by its colour specifications as written, literal or group name, and the attributes it sets to `true`; an attribute set to `false` looks like an unset one, so it does not make a new style.
Group names in `hl` are resolved with `nvim_get_hl{ link = false }`, also cached.
`ColorScheme` invalidates both caches: colours are resolved again when next asked for, and every pooled group keeps its name and is redefined from the new colours the next time a draw uses it, which also restores the groups the scheme's `:highlight clear` emptied.
No content is invalidated, because content stores styles, not group names.
Chunk styles merge over the segment's `hl`, and every segment closes by restoring its own group, so a chunk cannot leak its colour into a transition.
Resolving a group's colours honours `reverse`: many colour schemes define `StatusLine` reversed, so its visible background is its `fg`, and transitions must be coloured from what is visible.

### The group pool

All groups seamline defines are named `Seamline` followed by a number, so they are recognisable and never collide with a user's or a colour scheme's.
A dedicated highlight namespace would be the cleaner boundary, and the statusline does honour a window's namespace, but a window has only one, set with `nvim_win_set_hl_ns`: claiming it would take it from the user and from any plugin that uses it for the same window.

Neovim cannot delete a highlight group: `:highlight clear` empties it, but the name and its ID remain.
seamline therefore bounds the number of groups by reusing names rather than creating new ones:

- The pool maps styles to names and keeps a free list.
  A new style takes a free name, or the next number when none is free.
- A name is *live* while a stored statusline string — a memo, or a slot's last rendering — refers to it.
- When the pool holds more than 256 names, the next draw schedules a collection with `vim.schedule`, outside any draw: every name that is not live loses its style and is cleared and returned to the free list.
- Only names that are not live are reused, and that matters: redefining a group recolours every place already drawn with it, so reusing a live name would repaint a line that has not been redrawn.

The number of names in use is thereby bounded by the styles currently on screen plus 256, whatever the `hl` functions compute.
The expectation remains a small, fixed palette — the mode colours, a few severities — for which the pool never collects at all; collection exists so that a segment computing colours from data, such as a gradient by percentage, cannot grow the highlight table without bound.
Teardown in `setup` clears every name the pool has handed out and resets it.

## Errors

Providers, `key` functions, `render`, `fit`, `hl` functions, `when` predicates and click handlers run under `pcall`.
A `key` that returns anything but a string or a number fails like one that raises.
A failing synchronous segment is hidden; a failing async one keeps its last value and is retried, as described above; a failing `when` rejects its line.
Each error is stored, and `:checkhealth seamline` lists the stored errors.
`vim.notify` reports a segment, or a line's `when`, once per session: a synchronous one on its first error, an async one when it gives up, so failures that a retry recovers from stay silent.
A failing click handler is reported every time, since a click is a deliberate act and a silent failure would look like a click that missed.
A failure never breaks the rest of the line.

## Core segments

`seamline.segments` is a small library of segments built only on Neovim's own APIs, so a line can be composed without writing providers.
Each entry is a factory that takes options and returns an ordinary segment specification, which the caller may extend or override field by field:

```lua
local S = require'seamline.segments'
segments = {
    git = S.git{ throttle = 2000 },
    cursor = S.cursor{ priority = 60 },
}
```

| Segment | Reads | Shape |
|---|---|---|
| `mode` | `nvim_get_mode()` | Name and colour per mode |
| `cwd` | `getcwd()` per window | Keyed by directory, so a change of directory that fires no `DirChanged` still shows; adaptive, shortening folders as width runs out |
| `file` | Buffer name, `modified`, `readonly` | Adaptive path |
| `git` | `git` through `vim.system` | Async, keyed by directory; branch or detached HEAD |
| `diagnostics` | `vim.diagnostic.count()` | One chunk per severity |
| `lsp` | Each client's progress queue, `LspProgress` | One message per progress task, from its first report to its `end`, ticking a spinner only while busy |
| `search` | `searchcount()` | Current and total matches |
| `macro` | `reg_recording()` | Hidden unless recording |
| `showcmd` | `%S` | Slot |
| `cursor` | Cursor position and visual selection | Slot |
| `percent` | `%p` | Fixed |

The library doubles as the reference for writing segments: each one exercises a feature of the design, and its tests are that feature's end-to-end tests.

## Modules

| Module | Responsibility |
|---|---|
| `seamline` | `setup`, `draw`, `invalidate`, public types |
| `seamline.compose` | The body of `draw` for one line: entry lookups, synchronous providers, fitting, layout, transitions and serialisation into the statusline string |
| `seamline.spec` | Validation and normalisation of the configuration |
| `seamline.cache` | Entries, scope keys, versions, cleanup |
| `seamline.context` | Draw contexts from `g:statusline_winid`, scope contexts and scope keys |
| `seamline.scheduler` | Autocmds, timers, debounce and throttle, display records, async runs, redraw coalescing |
| `seamline.render` | Values to styled chunks with widths; `fit` memo |
| `seamline.layout` | Shed and refill under a budget, centring (pure) |
| `seamline.transition` | Boundary resolution and cells (pure) |
| `seamline.hl` | Style-to-group and group-to-colour caches, the group pool and its collection |
| `seamline.click` | Handler ids, the dispatcher, click context |
| `seamline.errors` | Stored errors per segment and line, and their notifications, deferred with `vim.schedule` because most errors arise while the statusline is evaluated |
| `seamline.health` | `:checkhealth seamline`: validity of the configuration and the stored errors |
| `seamline.segments` | Core segment factories |
| `seamline.clock` | `now()` and timers, the only source of time for the scheduler, so tests can substitute a virtual clock |
| `seamline.debug` | The spans of segments and transitions in the last draw of each statusline, so tests can check every transition cell against its neighbours |

## Testing and performance

Every behaviour this document describes is covered by hermetic tests, run locally and on GitHub Actions; `docs/testing.md` designs the harness, the test layers and the CI workflow.

Performance has explicit budgets, measured on a pinned baseline line of 15 segments from the core library:

| Operation | Budget |
|---|---|
| Memo hit | 5 µs |
| Slot splice | 10 µs |
| Full draw from cached values: `fit`, layout, transitions, concatenation | 50 µs |

The budgets hold for that simple line, not for every configuration.
A richer line, with more segments, several `when` predicates, `key` functions, costly `fit` functions or segments that change on every cursor move, takes longer, and that is accepted: such lines are measured to watch their cost, not held to the budgets.

`make bench` measures them on a developer machine and fails when a median of the baseline exceeds its budget.
It is not part of CI, whose shared runners are too noisy to measure microseconds; changes to the draw path report its numbers for review instead.

## Documentation and releases

User documentation is a help file, `:h seamline`, covering setup, the line and segment fields, the core segments and `seamline.invalidate`, and a README with a screenshot and a quick start.
This document stays the source of truth for behaviour; the help file documents the public interface.
Recipes in `recipes/`, ready-made lines and segments built only on that interface, are examples to use, compose or copy: they live outside the `seamline` namespace, are tested like the rest, and are not covered by semantic versioning, which keeps the non-goal of built-in themes and of segments for third-party plugins.

Releases follow semantic versioning, tagged `vX.Y.Z`, so lazy.nvim users can pin `version = '*'`.
`v0.1.0` is tagged once seamline replaces galaxyline in the author's configuration.
Before `1.0`, a minor version may break compatibility; every breaking change is marked `!` in its Conventional Commit and listed in a changelog generated from the commit history.

## Implementation order

1. The test harness and CI; then spec, cache and keys, render, layout, transitions, highlights and draw with synchronous, volatile and `on` segments.
2. Timers, debounce, throttle, async providers, retries and redraw coalescing.
3. Slots, clicks and `override_local`.
4. Core segments and benchmarks.
5. The help file and README.
6. Port the author's line onto seamline and replace galaxyline, then tag `v0.1.0`.

## Settled questions

Async runs are not cancelled when invalidated: an outdated result is still newer than the one on screen, and cancelling would starve the line under a stream of invalidations.
`fill` is one colour per line; transitions already treat the fill as a neighbour, so per-gap fills could be added without changing the model.
