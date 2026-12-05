# seamline.nvim — Implementation Plan

> **Design doc**: [seamline.nvim design](design.md)
> **Testing design**: [seamline.nvim testing and benchmarking](testing.md)
> **Author**: Immanuel Haffner
> **Created**: 2026-12-03
> **Status**: M0–M21 planned
>
> **Related**:
> - [Investigation](investigation.md) — the survey of galaxyline, the configuration it served, Heirline, lualine and smaller plugins, with measurements.

---

## Overview

seamline.nvim is built in 22 milestones, from an empty repository to a documented plugin ready for `v0.1.0`.
The pure modules come first — configuration, rendering, layout, transitions — because they need no editor and carry the design's central guarantee; the draw path then joins them into a working statusline, and every later milestone adds one capability on top of it: events, cache keys, the draw memo, timers, async providers, retries, slots, clicks, window-local statuslines, core segments, benchmarks, documentation.
The test harness and CI exist from the first milestone, so every capability lands with the tests the [testing design](testing.md) asks for.

### Constraints that hold for every milestone

- **The author's daily Neovim is never affected.** The consuming configuration loads seamline with `cond = false`, so lazy.nvim never sources it; replacing galaxyline happens outside this plan, after the last milestone, and only then is `v0.1.0` tagged ([Documentation and releases](design.md#documentation-and-releases)).
- **Every milestone is safe at merge.** `main` always passes CI, and `require'seamline'.setup()` always yields a valid statusline; behaviour a milestone does not implement yet falls back to something simpler and correct, named in that milestone.
- **Milestone labels stay in this file.** They never appear in code, comments, test names, commit messages or pull requests.
- **Tests declare coverage from the start.** Every test set carries `data = { covers = { … } }` naming the design sections it tests, although the check that enforces it arrives only in M17.

### Design decisions summary

| ID | Decision | Choice | Alternatives rejected |
|----|----------|--------|-----------------------|
| DD1 | What a segment is | A cached *provider* producing a value, and a pure *renderer* producing content for a width ([Concepts](design.md#concepts)) | One function doing both, as galaxyline's providers do |
| DD2 | Responding to width | Fixed, variant and adaptive segments, all reduced to one monotone `fit(value, ctx, width)` ([Fixed, variant and adaptive segments](design.md#fixed-variant-and-adaptive-segments)) | Separate code paths per kind |
| DD3 | What to shrink or hide | Two integer levels per segment, `shrink` ≤ `priority`; shrinking before hiding within a level ([Priorities](design.md#priorities)) | Shrink stages with floors (hard to predict); a single priority |
| DD4 | Order of layout and transitions | Layout first, transitions from the final visible sequence ([Transitions](design.md#transitions)) | Heirline's contraction after evaluation ([Heirline](investigation.md#heirline)); lualine's string post-processing ([Lualine](investigation.md#lualine)) |
| DD5 | Centring | `center` on the window's axis, falling back to the gap; never shedding for symmetry ([Groups](design.md#groups)) | Native `%=` gap centring only |
| DD6 | Per-line overrides | Only fields rendering, layout and clicks read; value cache shared ([Per-line overrides](design.md#per-line-overrides)) | Duplicate segments per line |
| DD7 | Sharing values across windows | `key = fun(ctx)` ([Cache keys](design.md#cache-keys)) | Caching inside providers |
| DD8 | Draw memo | Keyed on identities and versions of the displayed entries ([Draw](design.md#draw)) | A global generation counter; no memo |
| DD9 | When async runs start | Hybrid: on invalidation if displayed, else on the draw that displays it ([Async providers](design.md#async-providers)) | Only on draw; only on invalidation |
| DD10 | Context of a run | Scope context built live when the run starts | Reusing the last draw's context (reports the directory just left) |
| DD11 | Failure handling | Two retries with doubling delay, reset by invalidation, then *Failed* ([Async providers](design.md#async-providers)) | No retries; retrying on every redraw |
| DD12 | Outdated runs | Allowed to finish and stored ([Settled questions](design.md#settled-questions)) | Cancelling on invalidation (starves the line) |
| DD13 | Layout-neutral slots | Opt-in `width`, drawn as `%-n.n(…%)`, spliced into the memo ([Slots](design.md#slots)) | Always re-laying out |
| DD14 | Clicks | Named handlers selected by chunks, stable ids, one global dispatcher ([Clicks](design.md#clicks)) | Closures inside content |
| DD15 | Bounding highlight groups | A pool of reusable `Seamline<n>` names, collected past 256 ([The group pool](design.md#the-group-pool)) | A highlight namespace (one per window, would be taken from the user); deleting groups (impossible) |
| DD16 | Gap colour | One `fill` per line ([Settled questions](design.md#settled-questions)) | A fill per gap |
| DD17 | Window-local statuslines | Respected by default, `override_local = true` to take over ([Draw](design.md#draw)) | Always overriding |
| DD18 | Time in tests | All timing through `seamline.clock`, replaced by a virtual clock ([Time](testing.md#time)) | Sleeping tests |
| DD19 | Test execution | One Neovim per file, sequential; no parallel runner ([Running the suite](testing.md#running-the-suite)) | A parallel runner now |
| DD20 | Benchmarks | Local only, numbers attached to performance-sensitive changes ([Benchmarks](testing.md#benchmarks)) | Benchmarks in CI |
| DD21 | Releases | Semver; `v0.1.0` once seamline replaces galaxyline ([Documentation and releases](design.md#documentation-and-releases)) | Releasing earlier |
| DD22 | Introspection for tests | `seamline.debug` exposes the spans of segments and transitions of the last draw per statusline (M6) | Inferring spans from rendered cells |
| DD23 | Rounding a proportional split | Largest remainder, ties broken by line order (M3) | Plain rounding, whose shares need not sum to the deficit |

DD22 and DD23 were found while planning; `docs/design.md` lists `seamline.debug` in [Modules](design.md#modules) already, and gains DD23 with M3.

### Branch and repo setup

- **Repository**: `~/.local/share/nvim/lazy/seamline.nvim`, remote `git@ImmanuelHaffner:ImmanuelHaffner/seamline.nvim.git`.
- **Branching**: until `v0.1.0`, milestones land directly on `main`, in one or more signed Conventional Commits each; `main` passes CI after a milestone's last commit.
  Feature branches, a `dev` branch and pull requests start after `v0.1.0`.
- **Test commands**: `make test` (full suite), `make test FILES=tests/test_layout.lua` (one file), `SEED=<n> make test` (reproduce a property failure), `UPDATE_SCREENSHOTS=1 make test` (rewrite golden references), `make check-design-coverage` (from M17), `make bench` and `make bench-compare BASE=<ref>` (from M20).
- **Lint**: `make format-check` (StyLua) and `make typecheck` (LuaLS).

### New files

| File | Milestone | Purpose |
|------|-----------|---------|
| `lua/seamline/init.lua` | M0 | `setup`, `draw`, `invalidate`; grows with each milestone |
| `Makefile` | M0 | `deps`, `test`, lint targets; later `check-design-coverage`, `bench`, `bench-compare` |
| `scripts/test.sh` | M0 | Runs each test file in its own hermetic Neovim |
| `tests/init.lua` | M0 | `-u` file of test processes |
| `tests/child_init.lua` | M0 | `-u` file of child Neovims |
| `tests/helpers.lua` | M0 | Child setup, test sets with `covers`; grows with each milestone |
| `tests/fixtures/runner/` | M0 | Files that pass, fail and hang, for the runner's own tests |
| `.github/workflows/ci.yml` | M0 | Test matrix and lint; coverage job from M17 |
| `.stylua.toml`, `.luarc.json`, `.gitignore` | M0 | Formatting, type checking, ignored `deps/` and `memories/` |
| `lua/seamline/spec.lua` | M1 | Validation and normalisation |
| `lua/seamline/render.lua` | M2 | Content to styled chunks; fitters |
| `lua/seamline/layout.lua` | M3 | Shed, refill, placement |
| `lua/seamline/transition.lua` | M4 | Boundaries and cells |
| `lua/seamline/hl.lua` | M5 | Colour resolution and the group pool |
| `lua/seamline/context.lua` | M6 | Draw and scope contexts |
| `lua/seamline/cache.lua` | M6 | Entries and versions |
| `lua/seamline/compose.lua` | M6 | Joins render, layout, transitions and highlights into a statusline string |
| `lua/seamline/errors.lua` | M6 | Stored errors, notifications once |
| `lua/seamline/health.lua` | M6 | `:checkhealth seamline` |
| `lua/seamline/debug.lua` | M6 | Spans of the last draw, for tests |
| `lua/seamline/scheduler.lua` | M8 | Autocmds, targets, rate limits, timers, async runs, redraw coalescing |
| `lua/seamline/clock.lua` | M11 | `now()` and timers |
| `tests/clock.lua` | M11 | The virtual clock |
| `lua/seamline/click.lua` | M15 | Handler ids and the dispatcher |
| `scripts/check_design_coverage.lua` | M17 | Design-section coverage check |
| `lua/seamline/segments/*.lua` | M18, M19 | Core segments |
| `tests/screenshots/` | M18 | Golden references |
| `bench/line.lua`, `bench/run.lua`, `scripts/bench_compare.sh` | M20 | Benchmarks |
| `doc/seamline.txt`, `README.md` | M21 | User documentation |

### Milestone dependency graph

```mermaid
flowchart TD
  M0[M0 Scaffolding] --> M1[M1 Spec]
  M1 --> M2[M2 Render]
  M1 --> M5[M5 Highlights]
  M2 --> M3[M3 Layout]
  M2 --> M4[M4 Transitions]
  M3 --> M6[M6 Synchronous draw]
  M4 --> M6
  M5 --> M6
  M6 --> M7[M7 Setup reload]
  M6 --> M8[M8 Events]
  M6 --> M15[M15 Clicks]
  M6 --> M16[M16 Window-local statuslines]
  M6 --> M17[M17 Design coverage]
  M8 --> M9[M9 Cache keys]
  M9 --> M10[M10 Draw memo]
  M8 --> M11[M11 Clock and timers]
  M10 --> M12[M12 Async providers]
  M11 --> M12
  M12 --> M13[M13 Retries]
  M10 --> M14[M14 Slots]
  M14 --> M18[M18 Core segments]
  M11 --> M18
  M13 --> M19[M19 git segment]
  M18 --> M19
  M14 --> M20[M20 Benchmarks]
  M7 --> M21[M21 Help and README]
  M15 --> M21
  M16 --> M21
  M17 --> M21
  M19 --> M21
  M20 --> M21
```

Milestones on separate branches can be built in any order: M3, M4 and M5; M7, M8, M15, M16 and M17 after M6; M9–M10 and M11 after M8; M18 and M20 after M14.

---

## M0 — Scaffolding

**Goal**: The repository builds, tests and lints in CI, and `setup` installs a statusline that draws Neovim's default line, without any seamline logic yet.

### Work items

#### M0.1 — Entry point

- **File**: `lua/seamline/init.lua`
- **Content / Logic**:
  - `M.setup(opts)` stores `opts` unvalidated and sets `vim.o.statusline = "%!v:lua.require'seamline'.draw()"`.
  - `M.draw()` returns the constant `FALLBACK = '%<%f %h%w%m%r%=%-14.(%l,%c%V%) %P'`, the statusline `:h 'statusline'` gives as emulating the default line with `'ruler'`.
    Later milestones replace it; until M6 it is the safe fallback.
  - LuaCATS annotations for `seamline.Opts` as an opaque table.

#### M0.2 — Test harness

- **File**: `tests/init.lua`
- **Content / Logic**:
  - Prepends the repository root to `runtimepath`, appends `deps/mini.test`, and calls `require'mini.test'.setup{}` with the stdout reporter.
  - Sets nothing else; test processes start with `--clean -i NONE`.
- **File**: `tests/child_init.lua`
- **Content / Logic**: prepends the repository root to `runtimepath` and sets `termguicolors`; children are started by mini.test with `--clean` and this file as `-u`.
- **File**: `tests/helpers.lua`
- **Content / Logic**:
  - `H.new_set(covers, opts)` returns `MiniTest.new_set(opts)` with `data.covers = covers`, so every set declares design sections ([Coverage of the design](testing.md#coverage-of-the-design)).
  - `H.new_child()` returns a mini.test child restarted with `{ '-u', 'tests/child_init.lua' }` at 80×24, and `H.child_hooks(child)` the `pre_case` restart and `post_once` stop hooks.

#### M0.3 — Runner

- **File**: `scripts/test.sh`
- **Content / Logic**: implements [Running the suite](testing.md#running-the-suite):
  - Collects `tests/**/test_*.lua`, or the space-separated `FILES`.
  - For each file creates a temporary directory holding `HOME` and the four `XDG_*_HOME` variables, runs `nvim --headless --clean -i NONE -u tests/init.lua -c "lua MiniTest.run_file('<file>')"` under `timeout ${TIMEOUT:-60}`, and removes the directory.
  - Prints a summary of failed and hung files (exit status 124 means hung) and the total wall time, and exits non-zero if any file failed or hung.
  - Uses only POSIX `sh` and `timeout`, available on Ubuntu and, through coreutils as `gtimeout`, on macOS; the script picks whichever exists.

#### M0.4 — Makefile and tooling

- **File**: `Makefile`
- **Content / Logic**:
  - `MINI_TEST_REV := 35c67cb7f2dc` (mini.test `v0.18.0`); `deps/mini.test` clones `nvim-mini/mini.test` and checks out that commit.
  - `test: deps` runs `scripts/test.sh`; `FILES`, `TIMEOUT`, `SEED` and `UPDATE_SCREENSHOTS` pass through the environment.
  - `format`, `format-check` (StyLua on `lua tests scripts bench`), `typecheck` (`lua-language-server --check lua --checklevel=Warning`).
- **File**: `.stylua.toml` — 120 columns, four spaces, single quotes preferred, `call_parentheses = "None"` for `require 'module'` (StyLua always puts a space before a call without parentheses).
- **File**: `.luarc.json` — LuaJIT runtime, `vim` global, Neovim's runtime as library.
- **File**: `.gitignore` — `deps/`, `memories/`.

#### M0.5 — CI

- **File**: `.github/workflows/ci.yml`
- **Content / Logic** ([Continuous integration](testing.md#continuous-integration)):
  - Triggers on push to `main` and on pull requests; concurrency group per ref with `cancel-in-progress`.
  - `test` job, matrix `{ ubuntu-latest, v0.12.7 }`, `{ ubuntu-latest, stable }`, `{ macos-latest, stable }`, using `rhysd/action-setup-vim@v1` with `neovim: true`; caches `deps/` keyed on `MINI_TEST_REV`; installs coreutils on macOS; runs `make test`.
  - Sets `GOLDEN=1` on the stable entries, read from M18 on.
  - `lint` job: `JohnnyMorganz/stylua-action@v5` in check mode, and LuaLS from a pinned release running `make typecheck`.

### Tests

- **Test: setup installs the draw expression** — after `setup{}`, `vim.o.statusline` equals the `%!v:lua.require'seamline'.draw()` expression.
- **Test: draw yields the default line** — in a child, `nvim_eval_statusline` of the window's statusline equals `nvim_eval_statusline(FALLBACK)`.
- **Test: test processes are hermetic** — `HOME` and every `XDG_*_HOME` lie under a temporary directory, and `runtimepath` contains no entry from the user's configuration or data directories.
- **Test: children are hermetic** — a child's `runtimepath` holds only Neovim's runtime and the repository.
- **Test: the runner reports a failing file** — `scripts/test.sh` run on `tests/fixtures/runner/fixture_fail.lua` exits non-zero and names the file in its summary.
- **Test: the runner kills a hung file** — with `TIMEOUT=2` on `tests/fixtures/runner/fixture_hang.lua`, the runner exits non-zero within five seconds and reports the file as hung.
- **Test: the runner passes a passing file** — `fixture_pass.lua` exits zero and the summary prints the total time.

### Definition of Done

- [ ] `make test` passes locally on Linux and macOS and prints the total time.
  Linux locally; macOS only in CI, since no Mac is at hand.
- [x] CI is green on all three matrix entries and on `lint`.
- [x] `require'seamline'.setup{}` in a clean Neovim shows the default-looking statusline.
  True when this milestone landed; since M6 a configuration without lines draws an empty statusline.
- [x] The consuming configuration still has `cond = false` and is untouched.

---

## M1 — Configuration spec

**Goal**: `setup` validates and normalises its configuration, rejecting every invalid input the design names with a message that points at the offending field.

### Work items

#### M1.1 — Normalised types

- **File**: `lua/seamline/spec.lua`
- **Content / Logic**: `M.normalize(opts) -> seamline.Config | nil, string[]`, pure, returning either a fully defaulted configuration or every error found.

```lua
---@class seamline.Segment
---@field name string
---@field provider function
---@field async boolean
---@field render? fun(value, ctx): any         -- exactly one of render, fit
---@field fit? fun(value, ctx, width: integer): any
---@field placeholder? any
---@field timeout integer                       -- 10000
---@field retries integer                       -- 2
---@field retry_delay integer                   -- 1000
---@field hl table|function|nil
---@field scope 'global'|'tab'|'win'|'buf'      -- 'buf'
---@field key? fun(ctx): string|number
---@field on seamline.Trigger[]                 -- normalised to a list
---@field every? integer|fun(value): integer?
---@field debounce? integer
---@field throttle? integer
---@field priority integer                      -- 50
---@field shrink integer                        -- priority
---@field transition? seamline.Transition
---@field width? integer
---@field align 'left'|'right'                  -- 'left'
---@field on_click? function|table<string, function>
---@field volatile boolean                      -- no `on` and no `every`

---@class seamline.Trigger
---@field event string
---@field pattern? string|string[]
---@field target? fun(args): any

---@class seamline.LineEntry
---@field name string
---@field overrides table                       -- hl, priority, shrink, transition, on_click

---@class seamline.Line
---@field when? fun(ctx): boolean
---@field left seamline.LineEntry[]
---@field center seamline.LineEntry[]
---@field right seamline.LineEntry[]
---@field fill string
---@field edges boolean
---@field transitions { left: seamline.Cell[], right: seamline.Cell[], same?: seamline.Cell[] }
---@field centering 'window'|'gap'

---@class seamline.Config
---@field segments table<string, seamline.Segment>
---@field lines seamline.Line[]
---@field override_local boolean
```

#### M1.2 — Rules

- **File**: `lua/seamline/spec.lua`
- **Content / Logic**:
  - Line fields `fill`, `edges`, `transitions` and `centering` default from `setup` ([Line specification](design.md#line-specification)); `transitions` defaults to the powerline arrows of [Transitions](design.md#transitions).
  - Rejections, each producing `"<path>: <reason>"` such as `segments.cwd.shrink: must not exceed priority (90)`:
    unknown fields; missing `provider`; both `render` and `fit`; `shrink` above `priority`; non-integer or negative `priority`, `shrink`, `width`, `timeout`, `retries`, `retry_delay`, `debounce`, `throttle`; `width` together with `fit` or `shrink`; `debounce` together with `throttle`; an unknown `scope`, `align` or `centering`; an `on` event that is not an autocmd event (`vim.fn.exists('##' .. event) == 0`, `User` excepted); a line entry overriding a field outside `hl`, `priority`, `shrink`, `transition`, `on_click`; a line entry naming an unknown segment; a line without any entry.
  - `volatile` is derived, never accepted from the user.
- **File**: `lua/seamline/init.lua` — `setup` calls `spec.normalize`; on errors it reports them with `vim.notify(…, ERROR)` and keeps the previous configuration (the fallback line until M6).

### Tests

- **Test: defaults are filled in** — a segment with only `provider` normalises to `scope = 'buf'`, `priority = 50`, `shrink = 50`, `timeout = 10000`, `retries = 2`, `retry_delay = 1000`, `volatile = true`.
- **Test: shrink defaults to priority** — `priority = 90` without `shrink` yields `shrink = 90`.
- **Test: line fields default from setup** — a line without `fill` takes `setup`'s `fill`; one with its own keeps it.
- **Test: on is normalised to triggers** — `'DirChanged'`, `{ 'A', 'B' }` and `{ { 'User', pattern = 'GitHead' } }` all become lists of `seamline.Trigger`.
- **Test: every rejection the design names** — a parametrised case per rejection above, asserting the exact error path.
- **Test: all errors are reported at once** — a configuration with three faults yields three errors.
- **Test: an invalid setup keeps the previous line** — in a child, a valid `setup` then an invalid one leaves `vim.o.statusline` and the drawn line unchanged and emits one error notification.

### Definition of Done

- [x] `spec.normalize` is pure and tested in-process.
- [x] Every rejection listed in [Segment specification](design.md#segment-specification), [Per-line overrides](design.md#per-line-overrides), [Priorities](design.md#priorities) and [Slots](design.md#slots) has a case.
  Variants alongside `width` cannot be seen before `render` runs, so that rejection is a render-time error, in M14.
- [x] Test sets declare `covers` for those sections.

---

## M2 — Rendering

**Goal**: Values become styled chunks with display widths, and every segment exposes one monotone `fit` regardless of whether it is fixed, has variants or is adaptive.

### Work items

#### M2.1 — Content normalisation

- **File**: `lua/seamline/render.lua`
- **Content / Logic**: `M.content(content) -> seamline.Rendered | nil` implements [Segment specification](design.md#segment-specification) and [Styles](design.md#styles):
  - `nil`, `false`, `''` and `{}` are hidden (`nil`).
  - A string becomes one chunk; text chunks have `%` doubled and their width from `nvim_strwidth`.
  - `{ raw = '…', width = n }` passes through unescaped with width `n`; a raw chunk without `width` is measured once with `nvim_eval_statusline(raw, { maxwidth = 0 })` and the result cached by string.
  - A chunk's style fields (`fg`, `bg`, `bold`, …) are kept separately from the text; `click` names are kept as strings.

```lua
---@class seamline.Chunk
---@field text string        -- already escaped, or raw
---@field width integer
---@field style table        -- the chunk's own style fields, unmerged
---@field click? string

---@class seamline.Rendered
---@field chunks seamline.Chunk[]
---@field width integer
```

#### M2.2 — Fitters

- **File**: `lua/seamline/render.lua`
- **Content / Logic**: `M.fitter(segment, value, ctx) -> seamline.Fitter` builds the unified `fit` of [Fixed, variant and adaptive segments](design.md#fixed-variant-and-adaptive-segments):
  - For `render`: calls it once; plain content gives one width; `{ variants = {…} }` gives a list, and `fit(w)` returns the longest variant no wider than `w`, else the shortest.
  - For `fit`: `fit(w)` calls `segment.fit(value, ctx, w)`, memoised per `w`; variants returned from `fit` are an error.
  - `natural = fit(math.huge)`, `minimum = fit(0)`; a hidden result at `math.huge` hides the segment.
  - Errors raised by `render` or `fit` propagate to the caller, which owns `pcall` from M6.

```lua
---@class seamline.Fitter
---@field natural? seamline.Rendered     -- nil: hidden
---@field minimum? seamline.Rendered
---@field fit fun(width: integer): seamline.Rendered
```

#### M2.3 — Serialisation

- **File**: `lua/seamline/render.lua`
- **Content / Logic**: `M.serialize(rendered, base_style, group_of) -> string` merges each chunk's style over `base_style` and emits `%#<group>#text`, closing with the base style's group so a chunk cannot leak into a transition ([Highlights](design.md#highlights)); `group_of(style)` is injected, keeping the module pure until M5 supplies it.

### Tests

- **Test: percent signs are escaped in text** — `'50%'` serialises to `50%%`.
- **Test: raw chunks pass unescaped** — `{ raw = '%S', width = 10 }` serialises to `%S` with width 10.
- **Test: raw width is measured once** — a raw chunk without width calls the measuring function once for repeated renders of the same string.
- **Test: wide glyphs count their cells** — a Nerd Font icon and a CJK character have widths 1 and 2.
- **Test: empty content hides** — `nil`, `false`, `''` and `{}` each yield `nil`.
- **Test: chunk styles merge over the base style** — a chunk with only `fg` keeps the base `bg`.
- **Test: the segment closes in its own style** — the serialised string ends by restoring the base group.
- **Test: variants fit longest first** — variants of widths 12 and 3 give 12 at width 12, 3 at width 11, and 3 at width 0.
- **Test: adaptive fit is memoised per width** — calling `fit(20)` twice calls the user's `fit` once.
- **Test: natural and minimum widths** — an adaptive segment's natural and minimum equal `fit(∞)` and `fit(0)`.
- **Test: variants from fit are rejected** — a `fit` returning `{ variants = … }` raises an error naming the segment.

### Definition of Done

- [x] `render` is pure apart from the cached raw measurement, and tested in-process.
- [x] Every content form of [Segment specification](design.md#segment-specification) has a case.

---

## M3 — Layout

**Goal**: A pure function chooses every segment's width or hides it so the line fits the budget, following the priority rules and reproducing the design's worked examples.

### Work items

#### M3.1 — Solver

- **File**: `lua/seamline/layout.lua`
- **Content / Logic**: `M.solve(items, budget, boundary_width) -> seamline.Layout`, implementing [Algorithm](design.md#algorithm):
  - Starts with every item at its natural width; visits the sorted distinct levels of all `shrink` and `priority` values; stops as soon as the total fits.
  - At a level, splits the deficit, capped by the combined slack, among the level's shrinkable items in proportion to their slack, by largest remainder with ties broken by line order (DD23), and calls each item's `fit` with its reduced target.
  - Then hides the level's items one at a time, the one farthest from its group's anchor first (left: the rightmost; right: the leftmost; center: the outermost), recomputing the total after each.
  - Refill visits the levels that lost width in descending order: first grows shrunk items towards natural, then shows hidden items whose minimum fits the surplus, nearest the anchor first, each at the widest fit the surplus allows.
  - The total is the sum of item widths plus `boundary_width(a, b)` for every adjacent pair of the visible sequence `EDGE, left, FILL, [center, FILL], right, EDGE`, where `layout.FILL` and `layout.EDGE` stand for gaps and outer edges, recomputed whenever visibility changes.
  - Items come in line order; layout derives each one's distance from its group's anchor.

```lua
---@class seamline.LayoutItem
---@field id any
---@field group 'left'|'center'|'right'
---@field natural integer
---@field minimum integer
---@field fit fun(width: integer): integer -- width of the fitted content
---@field shrink integer
---@field priority integer

---@class seamline.Layout
---@field widths table<any, integer|false>   -- by id; false: hidden
---@field total integer
---@field left integer                       -- cells of each side, boundaries included
---@field center integer
---@field right integer
---@field has_center boolean
```

#### M3.2 — Placement

- **File**: `lua/seamline/layout.lua`
- **Content / Logic**: `M.place(layout, budget, centering) -> { left_gap: integer, right_gap?: integer }` centres `center` on the window, or in the gap when a side reaches past its half or `centering = 'gap'` ([Groups](design.md#groups)); gaps may be zero, and `right_gap` is `nil` when no centre segment is visible.

#### M3.3 — Generators

- **File**: `tests/helpers.lua`
- **Content / Logic**: `H.random_line(rng)` generates items with random groups, widths, slack, forms and levels; `H.rng()` seeds from `SEED` or a fixed default and prints the seed when a case fails ([Properties](testing.md#properties)).

### Tests

- **Test: budget 95 sheds git to its icon** — the first row of [Examples](design.md#examples): `git` 3, total 91.
- **Test: budget 85 shrinks cwd and refills git's icon** — `cwd` 33, `git` 3, total 84.
- **Test: budget 60 leaves lsp untouched** — `cwd` 11, `git` hidden, `lsp` 30, total 59.
- **Test: default shrink trades the breadcrumb for the path** — `cwd` with `shrink = 90` at 60: `lsp` hidden, `cwd` 40, total 58.
- **Test: a shared level splits by slack and refills the fine segment** — `cwd` and `lsp` at level 40, budget 74: `cwd` 26, `lsp` 30, total 74.
- **Test: layout stops at the first level that fits** — no item above that level loses width.
- **Test: shrinking precedes hiding within a level** — a level holding a shrinkable and a hideable item shrinks first.
- **Test: the farthest item hides first** — two equal-priority left items: the right one goes.
- **Test: proportional shares sum to the deficit** — largest-remainder shares add up exactly, ties by line order.
- **Test: window centring and gap fallback** — `center` sits on the axis when both sides fit their halves, and in the gap otherwise.
- **Test: centring never sheds** — a configuration whose centre would need a hidden segment to stay on the axis keeps the segment.
- **Property: the line fits or everything below the top level is gone** — for generated lines and budgets.
- **Property: layout is deterministic** — solving the same input twice gives the same result.
- **Property: refill never exceeds the budget** — total ≤ budget whenever any item is visible below its natural width.

### Definition of Done

- [x] `layout` is pure and tested in-process; the five worked examples pass with the numbers in the design.
- [x] Property tests run 500 generated lines per seed, and a failure prints its seed.
- [x] `docs/design.md` [Algorithm](design.md#algorithm) states the largest-remainder rule (DD23).

---

## M4 — Transitions

**Goal**: A pure function resolves the transitions of a visible sequence into coloured cells, and the test helpers can check that a drawn line is seamless.

### Work items

#### M4.1 — Resolver

- **File**: `lua/seamline/transition.lua`
- **Content / Logic**: implements [Transitions](design.md#transitions):
  - `M.resolve(seq, line) -> seamline.Boundary[]` over the visible sequence from `M.sequence(left, center, right)`, which interleaves `layout.FILL` for the gaps; one boundary per position, edges included.
  - Elements are `seamline.Side`s: group, the centre's `half` from `M.halves(n)`, the visible colours at both edges, and the segment's `transition`; `line` carries the transitions, `edges` and the resolved `fill`.
  - Ownership: in `left` the boundary after a segment, in `right` the one before; in `center` the segment beside a gap, and between two centre segments the one nearer the line's middle centre entry, facing away from it; a boundary across the middle belongs to its left side.
  - A cell with `ink = 'left'|'right'` takes that side's background as `fg` and the other's as `bg`; `ink = 'fg'` uses the owner's foreground over the other side's background; equal backgrounds use `same`, or no cells.
  - The owner's `transition` replaces the line's `left` or `right` where backgrounds differ; `edges = true` adds outer boundaries against `fill`, facing outwards; a zero-width gap puts its two boundaries back to back.
  - `M.edge_colors(rendered, base_style, fill, color, force)` gives the visible colours at a segment's edges: its first and last chunks, else its base style, else `fill` for the background, honouring `reverse` ([Styles](design.md#styles)); `color` is injected, as `hl.color` from M5.
  - `M.width(a, b, line) -> integer` gives the cell count of the boundary between two elements.
- **File**: `lua/seamline/layout.lua` — `boundary_width(a, b, wa, wb)` receives the widths chosen so far, re-counted beside every width change, and refill undoes a step whose boundaries would overflow ([Algorithm](design.md#algorithm)); compose answers it from the `Side` of each item's rendering at that width.

```lua
---@class seamline.Boundary
---@field after integer                 -- index in the sequence, 0 for the left edge
---@field owner? 'left'|'right'
---@field cells { glyph: string, fg?: string, bg?: string, ink: 'left'|'right'|'fg' }[]
```

#### M4.2 — Seamless check

- **File**: `tests/helpers.lua`
- **Content / Logic** ([Asserting on lines](testing.md#asserting-on-lines)):
  - `H.cells(child, win)` evaluates a window's statusline with `nvim_eval_statusline{ winid = win, highlights = true }` and resolves each cell's stacked groups to `{ text, fg, bg, bold, italic, … }`, one record per display cell.
  - `H.expect_seamless(cells, spans)` checks every transition cell against the drawn cells beside its span, per its `ink`; `spans` name the segment spans, each transition's start, owner, neighbours and inks, and the fill colour, and come from `seamline.debug` from M6 (DD22), and from the test itself here.

### Tests

- **Test: left group owns the boundary after** — `A | B` in `left` draws `A`'s glyph inked with `A`'s background over `B`'s.
- **Test: right group owns the boundary before** — mirrored.
- **Test: centre boundaries mirror the sides** — left of the centre uses `right`, right of it uses `left`.
- **Test: equal backgrounds use same, or nothing** — with and without `same`.
- **Test: ink fg uses the owner's foreground** — over the shared background.
- **Test: multi-cell transitions colour each cell** — the centred diagonal `🮞🮜` has two cells inked from opposite sides.
- **Test: a segment's transition overrides the line's** — at the boundary it owns only.
- **Test: edges transition against fill when enabled** — and have no cells by default.
- **Test: a zero-width gap draws both boundaries back to back** — with no fill cell between.
- **Test: chunk backgrounds decide the edges** — a segment whose first chunk sets `bg` is met with that colour.
- **Test: a segment without a background inherits fill** — its boundaries use `fill`.
- **Test: the seamless check catches a wrong colour** — `H.expect_seamless` fails on a synthetic line with one mis-inked cell and passes on the corrected one.
- **Property: no boundary borders a hidden item** — for generated sequences, every boundary's sides are visible items or fill.

### Definition of Done

- [x] `transition` is pure and tested in-process; every rule of [Transitions](design.md#transitions) has a case.
- [x] `H.cells` and `H.expect_seamless` are tested on synthetic input.

---

## M5 — Highlights

**Goal**: Styles map to a bounded pool of `Seamline<n>` groups, and colour names resolve to visible colours, honouring `reverse` and colour-scheme changes.

### Work items

#### M5.1 — Resolution

- **File**: `lua/seamline/hl.lua`
- **Content / Logic**:
  - `M.color(spec, which) -> string|nil` returns `#rrggbb` for a literal, or the `fg`/`bg` of a group via `nvim_get_hl(0, { name = spec, link = false })`, swapping them when the group sets `reverse` ([Highlights](design.md#highlights)); results are cached by `(spec, which)`.
  - `M.on_colorscheme()` clears the colour cache; the `ColorScheme` autocmd is created in M6.

#### M5.2 — Group pool

- **File**: `lua/seamline/hl.lua`
- **Content / Logic**: implements [The group pool](design.md#the-group-pool):
  - `M.group(style) -> string` keys the style by its colour specs and the attributes it sets, returns its pooled name, or takes the lowest free name, or `Seamline<n+1>`, defining it with `nvim_set_hl`; an entry defined before the last `on_colorscheme` is redefined when next used.
  - `M.size()`, `M.over_limit()` (`size > M.LIMIT`, 256), `M.collect(live: table<string, true>)` clears every name not in `live` (`nvim_set_hl(0, name, {})`) and returns it to the free list; `M.reset()` clears all names and empties the pool.
  - Collection is triggered by its caller when `M.over_limit()`; until M10 the live set is the names of the strings returned by the latest draw of each statusline.

### Tests

- **Test: one style, one group** — equal styles built in different orders share a name.
- **Test: names follow the Seamline pattern** — `Seamline1`, `Seamline2`, ….
- **Test: reverse swaps the visible background** — a reversed `StatusLine` resolves `bg` to its `fg`.
- **Test: linked groups are followed** — a group linking to another resolves to the target's colours.
- **Test: a colour-scheme change re-resolves** — after `on_colorscheme`, a redefined group yields its new colour.
- **Test: collection frees only names not live** — of 300 names with 10 live, 290 are cleared and reused; the 10 keep their definitions.
- **Test: live names are never reused** — a new style after collection never receives a live name.
- **Test: no collection at or below 256** — the caller's threshold check stays false.
- **Test: reset clears every name** — afterwards `nvim_get_hl` of each former name is empty.

### Definition of Done

- [x] `hl` tests run in fresh children, since they define highlight groups.
- [x] The number of defined names after any sequence in the tests is at most the live names plus 256.

---

## M6 — Synchronous draw

**Goal**: `draw` renders real lines from synchronous providers: line selection, contexts, the cache by scope, styles, per-line overrides and errors, with every segment recomputed on each draw until M8 makes `on` effective.

### Work items

#### M6.1 — Contexts

- **File**: `lua/seamline/context.lua`
- **Content / Logic** ([Contexts](design.md#contexts)):
  - `M.draw_ctx()` from `g:statusline_winid`: `win`, `buf`, `tab`, `cwd`, `filetype`, `buftype`, `active` (the window is current), `budget` (`columns` under `laststatus=3`, else the window width).
  - `M.scope_ctx(scope, draw_ctx)` builds a fresh table with only the fields the scope allows; `M.scope_key(scope, draw_ctx)` returns the window, buffer or tab ID, or `true` for `global`.

```lua
---@class seamline.DrawCtx
---@field win integer
---@field buf integer
---@field tab integer
---@field cwd string
---@field filetype string
---@field buftype string
---@field active boolean
---@field budget integer
```

#### M6.2 — Cache

- **File**: `lua/seamline/cache.lua`
- **Content / Logic** ([Cache](design.md#cache)): entries per `(segment, key)`; `M.get(segment, key)`, `M.store(entry, value)` (clears the fitter, bumps `version`), `M.mark_stale(entry)`, `M.reset()`.

```lua
---@class seamline.Entry
---@field segment string
---@field key any
---@field value any
---@field has_value boolean
---@field stale boolean
---@field version integer
---@field style? table          -- result of the segment's hl, evaluated on store
---@field fitter? seamline.Fitter
```

#### M6.3 — Composition

- **File**: `lua/seamline/compose.lua`
- **Content / Logic**: `M.line(line, draw_ctx, segments) -> string, seamline.Spans`:
  - For each entry, gets the cache entry; in this milestone every synchronous provider runs on every draw (the fallback until M8), its result stored, `hl(value, ctx)` evaluated on store; async entries stay empty and show their `placeholder` until M12.
  - Builds fitters, layout items and the visible sequence; calls `layout.solve` with a `boundary_width` answering `transition.width` from each item's edge colours at the width asked, then `transition.resolve` and `layout.place`; serialises segments with `render.serialize` and `hl.group`, boundaries as cells, gaps as `fill`; prefixes `%<`.
  - Every group gets both colours and `nocombine`: a style without `bg` takes `fill`, without `fg` the fill group's foreground ([Styles](design.md#styles)).
  - A `fit` that raises during layout hides its segment, and the line is laid out again without it.
  - Applies overrides: `priority`, `shrink`, `transition` replace; `hl` replaces the base style, or with `force = true` merges over every chunk ([Styles](design.md#styles)).
- **File**: `lua/seamline/init.lua`
- **Content / Logic**: `draw()` picks the first line whose `when(draw_ctx)` returns true, a raising `when` counting as false ([Draw](design.md#draw)); with no line, returns `''`.
  `setup` creates the `Seamline` augroup with the `ColorScheme` autocmd calling `hl.on_colorscheme` and requesting `redrawstatus!`.
  The latest string per window is the live set for `hl.collect`, scheduled with `vim.schedule` when `hl.over_limit()`.
- **File**: `lua/seamline/debug.lua`
- **Content / Logic**: `M.last(win) -> seamline.Spans`: the fill colour, budget and total, segment spans `{ name, start, width }`, and transition spans `{ start, owner, left, right, inks }` from the latest draw of that statusline (DD22); `H.line(child, win)` reads it, runs `H.expect_seamless`, and is how every draw-path test draws.

#### M6.4 — Errors

- **File**: `lua/seamline/errors.lua`
- **Content / Logic** ([Errors](design.md#errors)): providers, `render`, `fit`, `hl` and `when` run under `pcall`; a failing segment is hidden; errors are stored per segment with message and time; `vim.notify` reports a segment or a line's `when` once per session.
- **File**: `lua/seamline/health.lua` — `:checkhealth seamline` lists the configuration's validity and the stored errors.

### Tests

- **Test: the first accepting line is drawn** — a neo-tree window draws the neo-tree line, others the general line.
- **Test: a failing when counts as false** — the next line is drawn and one notification is emitted for repeated draws.
- **Test: each window draws its own statusline under laststatus=2** — two windows with different buffers show their own file segments.
- **Test: the budget follows laststatus** — `columns` under `laststatus=3`, the window width under `laststatus=2`.
- **Test: providers see exactly their scope context** — parametrised over the four scopes, asserting the keys of the received `ctx`.
- **Test: the design's setup example draws** — the example of [Concepts](design.md#concepts) with stub providers renders, seamless.
- **Test: diagnostics colour their counts** — the [Styles](design.md#styles) example shows three foregrounds over one background.
- **Test: hl receives the value** — the mode segment's background follows the mode name.
- **Test: per-line overrides apply to that line only** — `{ 'git', priority = 95 }` survives a narrow neo-tree line while the general line drops `git`.
- **Test: a forced hl dims chunks** — the inactive line of [Per-line overrides](design.md#per-line-overrides) paints over chunk colours.
- **Test: percent signs survive end to end** — a provider returning `'50%'` shows `50%`.
- **Test: a failing provider hides its segment only** — the rest of the line draws and stays seamless; `:checkhealth seamline` lists the error.
- **Test: errors are reported once per session** — a provider failing on every draw notifies once.
- **Test: a colour-scheme change recolours the line** — after `:colorscheme`, cells take the new colours.
- **Property: drawn lines are seamless** — generated configurations drawn in a child pass `H.expect_seamless` at random widths.

### Definition of Done

- [x] `require'seamline'.setup(<the design's example>)` draws a correct, seamless line in a clean Neovim.
  Its async `git` segment stays hidden until async providers exist, in M12.
- [x] Every draw-path test calls `H.expect_seamless`.

---

## M7 — Setup reload

**Goal**: Calling `setup` again tears down everything the previous call created and rebuilds, so configurations can be reloaded during development.

### Work items

#### M7.1 — Teardown

- **File**: `lua/seamline/init.lua`
- **Content / Logic** ([Setup and reload](design.md#setup-and-reload)):
  - `M._teardown()` clears the `Seamline` augroup, calls `cache.reset()`, `hl.reset()`, `errors.reset()`, `debug.reset()`, and the reset functions later milestones add (timers in M11, runs in M12, click ids in M15); each module exposes `reset()`.
  - `setup` validates first; only a valid configuration triggers teardown, rebuild, re-setting `statusline` and `redrawstatus!`.

### Tests

- **Test: a second setup draws the new configuration** — the line changes without restarting.
- **Test: repeated setup does not accumulate autocmds** — the `Seamline` augroup has the same autocmds after one and after ten calls.
- **Test: setup clears highlight groups it created** — names from the first configuration are empty after the second `setup`.
- **Test: errors reset with setup** — a segment that failed before reports again after `setup`.
- **Test: invalid setup keeps the running configuration** — the previous line keeps drawing.

### Definition of Done

- [x] Every module with state has `reset()`, and teardown calls each.
- [x] Later milestones extend the "repeated setup" test with their own state (timers, runs, click ids).
  M8 extended it for its autocmds, M11 for timers, M12 and M13 for runs and pending retries, M15 for click ids.

---

## M8 — Events

**Goal**: `on` invalidates values, so values are cached between events; segments without `on` or `every` become the only ones recomputed per draw.

### Work items

#### M8.1 — Triggers and targets

- **File**: `lua/seamline/scheduler.lua`
- **Content / Logic** ([Scheduling](design.md#scheduling)):
  - Creates one autocmd per trigger in the `Seamline` augroup.
  - Default targets, as listed in [Scheduling](design.md#scheduling): buffer events target `args.buf` for `buf` scope; `CursorMoved`, `CursorMovedI` target the current window for `win` scope and the current buffer for `buf` scope; every other event, and every event of a segment with `key`, invalidates all entries.
  - A trigger's `target(args)` overrides the default; returning `nil` means all, and raising is reported and means all.
  - `M.invalidate(name, key?)`, exposed as `require'seamline'.invalidate`, which raises for an unknown segment; marking an entry already stale changes nothing.
- **File**: `lua/seamline/compose.lua` — a segment is recomputed on draw only if volatile, empty or stale; `cache.mark_stale(entry, async)` bumps a synchronous entry's version only.
  Until timers exist, a segment with `every` is recomputed on every draw, like a volatile one.

#### M8.2 — Redraws and cleanup

- **File**: `lua/seamline/scheduler.lua`
- **Content / Logic**:
  - `M.request_redraw(all)` coalesces requests within one event-loop tick via `vim.schedule` into one `redrawstatus`, or `redrawstatus!` when any request concerned an entry other than a `win` entry of the current window and `laststatus` is not 3.
  - `WinClosed`, `BufWipeout` and `TabClosed` drop the entries keyed by that ID; `cache.entries(name)` and `cache.drop(name, key)` serve them.

### Tests

- **Test: values are cached between events** — a provider with `on = 'User'` runs once across ten redraws and again after `doautocmd User`.
- **Test: buffer events target their buffer** — `TextChanged` in buffer A invalidates A's entry only.
- **Test: editor-wide events invalidate everything** — `FocusGained` marks every entry stale, although `args.buf` is the current buffer.
- **Test: cursor events target the current window** — the cursor segment declared as in [Segment specification](design.md#segment-specification) refreshes only the current window.
- **Test: a custom target narrows invalidation** — `target = function(args) return args.data.buf end`.
- **Test: invalidate by name and key** — `seamline.invalidate('x')` and `invalidate('x', buf)`.
- **Test: invalidations in one tick redraw once** — five invalidations in one callback cause one draw.
- **Test: volatile segments run on every draw** — a segment without `on` or `every` runs per draw.
- **Test: closing a window drops its entries** — the cache holds no entry keyed by the closed window.
- **Test: repeated setup leaves one autocmd per trigger** — extends M7's test.

### Definition of Done

- [x] Every default target of [Scheduling](design.md#scheduling) has a case.
  The rule for segments with `key` is tested with keys, in M9.
- [x] The fallback "recompute on every draw" is gone for segments with `on`.
  A segment that also sets `every` is still recomputed on every draw until timers exist, in M11.

---

## M9 — Cache keys

**Goal**: `key = fun(ctx)` shares a value among everything with the same derived key, bounded per segment.

### Work items

#### M9.1 — Keyed entries

- **File**: `lua/seamline/cache.lua`, `lua/seamline/compose.lua`
- **Content / Logic** ([Cache keys](design.md#cache-keys)):
  - On draw, a segment with `key` computes `key(scope_ctx)` under `pcall` (an error, or a result that is not a string or a number, hides the segment and is reported like a provider error) and looks the entry up under it with `cache.get_keyed`.
  - Keyed entries live in a per-segment LRU of 64, ordered by last display; eviction drops the least recently displayed.
  - Every event of a segment with `key` invalidates all its entries; `WinClosed` and the other cleanup events do not drop keyed entries.

### Tests

- **Test: windows with the same key share one value** — two windows in one directory call the provider once.
- **Test: a new window with a known key draws at once** — its first draw shows the value with no provider call.
- **Test: lcd moves a window to another entry** — after `:lcd`, the window shows the other directory's value.
- **Test: the 65th key evicts the least recently displayed** — and redisplaying an evicted key recomputes it.
- **Test: a failing key hides its segment** — and is reported once.

### Definition of Done

- [x] The `git` example of [Concepts](design.md#concepts), with a stub provider, runs once per directory.
  The stub is synchronous, since async providers arrive in M12.

---

## M10 — Draw memo

**Goal**: A draw whose line, `active`, budget and displayed entries are unchanged returns the stored string without rendering or layout.

### Work items

#### M10.1 — Memo

- **File**: `lua/seamline/init.lua`
- **Content / Logic** ([Draw](design.md#draw)):
  - Per drawn statusline (window, or one under `laststatus=3`), stores the chosen line, `active`, budget, and `{ entry, version }` for every entry the line resolved to, versions taken after the draw stored its values.
  - `compose.resolve` finds the entries, running only `key`; a draw recomputes `when` and resolves, and on a full match returns the stored string and records the memo's spans for its window.
  - Lines with a volatile segment, or one with `every` until M11, skip the memo, and so does a draw in which a segment failed; `ColorScheme` drops all memos; the memo's strings join the live set for `hl.collect`, and a hit schedules a due collection like any draw.

```lua
---@class seamline.Memo
---@field line integer
---@field active boolean
---@field budget integer
---@field entries seamline.Entry[]
---@field versions integer[]
---@field str string
```

### Tests

- **Test: an unchanged draw neither renders nor lays out** — spies on `fit` and `layout.solve` stay at zero calls on the second draw.
- **Test: a version change misses** — invalidating one value recomputes the line.
- **Test: switching buffers misses although versions match** — the entry identities differ.
- **Test: one window's change keeps another's memo** — under `laststatus=2`, a change to window A's entries leaves window B's memo hit.
- **Test: a budget change misses** — after `:vertical resize`.
- **Test: volatile lines never hit** — a line with a volatile segment renders every draw.
- **Test: a colour-scheme change drops memos** — the next draw renders.
- **Test: collection keeps memoised groups** — with more than 256 names, collection never clears a name a memo uses.

### Definition of Done

- [x] A memo hit runs no provider, `fit`, layout or transition code, verified by spies.

---

## M11 — Clock and timers

**Goal**: All timing goes through `seamline.clock`, `every` refreshes values on timers, and invalidations can be debounced or throttled per key.

### Work items

#### M11.1 — Clock

- **File**: `lua/seamline/clock.lua`
- **Content / Logic**: `M.now()`, `M.timer() -> { start(ms, repeat_ms, cb), stop(), close() }` wrapping `vim.uv`, with callbacks scheduled onto the main loop; `M.set_impl(impl)` for tests.
- **File**: `tests/clock.lua`
- **Content / Logic**: the virtual clock ([Time](testing.md#time)); `H.advance(ms)` fires due timers in order; `H.settle()` runs `vim.wait` until no scheduled callback remains.

#### M11.2 — Timers and rate limits

- **File**: `lua/seamline/scheduler.lua`
- **Content / Logic** ([Scheduling](design.md#scheduling)):
  - `every = n` shares one timer per distinct interval; `every = fun(value)` is evaluated after each store and sets the entry's interval, `nil` stopping it.
  - `debounce` and `throttle` keep state per target key, with a separate bucket for invalidations of all entries; throttle is leading plus trailing.
  - Teardown stops and closes all timers.

### Tests

- **Test: every refreshes on its interval** — after `advance(1000)` with `every = 500`, the provider ran twice more.
- **Test: segments with one interval share a timer** — two segments with `every = 500` create one timer.
- **Test: a function every ticks only while busy** — returning 100 while a fake value is busy and `nil` afterwards stops invalidations.
- **Test: debounce waits for quiet** — three invalidations 100 ms apart with `debounce = 300` apply once, 300 ms after the last.
- **Test: throttle applies first and last** — invalidations within the period collapse into one trailing application.
- **Test: rate limits are per key** — the A/B diagnostics scenario of [Scheduling](design.md#scheduling): B refreshes 300 ms after its update while A keeps changing.
- **Test: repeated setup stops every timer** — no timer fires after teardown.

### Definition of Done

- [x] No module but `seamline.clock` touches `vim.uv` timers or reads time.
  That includes the wall-clock time stored with errors, `clock.time()`.
- [x] No test sleeps.

---

## M12 — Async providers

**Goal**: Async providers deliver values without blocking the draw, started by the hybrid rule with a context built when the run starts; a failure gives up at once until M13 adds retries.

### Work items

#### M12.1 — Display records and run state

- **File**: `lua/seamline/scheduler.lua`, `lua/seamline/cache.lua`
- **Content / Logic** ([Async providers](design.md#async-providers)):
  - Display records per drawn statusline, replaced on memo misses, dropped on `WinClosed`; an entry is displayed if any record holds it.
  - Run state per entry; `invalidations` counts invalidations since the run started.

```lua
---@class seamline.Run
---@field state 'idle'|'running'|'backoff'|'failed'
---@field invalidations integer
---@field handle? { kill: fun() }|fun()
---@field deadline? integer
---@field attempt integer          -- used from M13
```

#### M12.2 — Starting and delivering

- **File**: `lua/seamline/scheduler.lua`
- **Content / Logic**:
  - Invalidation of a displayed entry starts a run at once; a draw finding an entry stale or empty and idle schedules one with `vim.schedule`.
  - A run builds the scope context from the scope key and live state when it starts, calls `provider(ctx, done)`, keeps the returned handle, and arms `timeout` on the clock.
  - `done(value, err)` from any context is scheduled onto the main loop; a late `done` after timeout or teardown is ignored.
  - Success always stores, requests a redraw, becomes fresh if no invalidation arrived, otherwise restarts at once if displayed or waits for a draw.
  - Failure (error, `done(nil, err)`, timeout) keeps the value, records the error, notifies once and enters `failed` until the next invalidation.
  - Marking an async entry stale does not bump its version; an entry with no value draws `placeholder` or nothing.
  - Teardown and entry drops cancel runs through their handles.

### Tests

- **Test: each transition of the state diagram** — one parametrised case per edge of the diagram in [Async providers](design.md#async-providers), excluding *Backoff*.
- **Test: a draw never waits** — the line draws from the stale value while a run is pending.
- **Test: placeholder shows before the first value** — and nothing without one.
- **Test: one run at a time** — invalidations during a run start no second run.
- **Test: outdated results are stored and rerun** — a run invalidated meanwhile stores its value and the next run starts.
- **Test: a steady stream of invalidations keeps the line moving** — successive values appear.
- **Test: invalidation starts displayed entries only** — `FocusGained` with forty buffer entries runs the provider for the displayed ones.
- **Test: hidden entries catch up on draw** — showing a hidden buffer schedules its run.
- **Test: a run's context is built when it starts** — the regression for the trap in [Async providers](design.md#async-providers): after `:cd`, the run sees the new directory.
- **Test: done from a fast context is stored** — a provider calling `done` inside a `vim.uv` callback.
- **Test: a timeout cancels through the handle** — the fake handle's `kill` is called, and a late `done` is ignored.
- **Test: a failure keeps the value** — `done(nil, 'boom')` leaves the old value drawn and notifies once.
- **Test: repeated setup cancels runs** — handles are killed on teardown.

### Definition of Done

- [x] Fake providers from `H.fake_provider()` drive every async test; none spawns a process.
  The one exception is the fast-context case, whose provider calls `done` from a `vim.uv` async handle instead.
- [x] The draw path schedules runs but never starts one, verified by a spy on `provider` during `draw`.

---

## M13 — Retries

**Goal**: A failed run is retried with backoff before the entry gives up, and invalidation starts over.

### Work items

#### M13.1 — Backoff

- **File**: `lua/seamline/scheduler.lua`
- **Content / Logic** ([Async providers](design.md#async-providers), *Failure and retries*):
  - On failure with attempts left, enters `backoff` and arms `retry_delay * 2^(attempt-1)`; `backoff` counts as in flight.
  - When the delay ends, retries if displayed, else becomes stale with attempts reset.
  - An invalidation during `backoff` or during the failing run cancels the delay and starts at once with attempts reset; success resets the count.
  - After the last attempt, enters `failed`; `vim.notify` fires when an entry gives up, not on each failure.
  - `nil` is a value, never retried.

### Tests

- **Test: defaults try at 0, 1 and 3 seconds** — with the virtual clock, three attempts at those times, then `failed`.
- **Test: backoff counts as in flight** — no draw or invalidation starts a parallel run during the delay.
- **Test: invalidation during backoff restarts with full attempts** — three more attempts follow.
- **Test: an entry not displayed after the delay becomes stale** — and the next draw starts a full set.
- **Test: success resets the count** — a later failure retries twice again.
- **Test: notification only on giving up** — a failure recovered by a retry stays silent.
- **Test: nil is not retried** — a provider delivering `nil` runs once and hides the segment.

### Definition of Done

- [x] Every *Backoff* and *Failed* edge of the state diagram has a case.

---

## M14 — Slots

**Goal**: Segments with `width` occupy constant width, and a change confined to slots is spliced into the memoised line without layout.

### Work items

#### M14.1 — Fixed width

- **File**: `lua/seamline/render.lua`, `lua/seamline/compose.lua`
- **Content / Logic** ([Slots](design.md#slots)):
  - A slot serialises as `%-n.n(…%)`, or `%n.n(…%)` with `align = 'right'`; its layout item has `natural = minimum = n`.
  - Variants from a slot's `render` raise an error naming the segment.

#### M14.2 — Splicing

- **File**: `lua/seamline/init.lua`
- **Content / Logic** ([Draw](design.md#draw)):
  - The memo additionally stores the string as parts split at slots, with each slot's visibility and edge backgrounds.
  - When every changed version belongs to a slot and each slot keeps its visibility and backgrounds, re-renders those slots and joins the parts; otherwise falls back to a full draw.
  - A volatile slot re-renders each draw without disqualifying its line from the memo.

```lua
---@class seamline.MemoParts
---@field parts string[]                         -- odd: fixed text, even: slots
---@field slots { entry: seamline.Entry, visible: boolean, bg_left: string, bg_right: string }[]
```

### Tests

- **Test: a slot keeps its width** — `1,1` and `1234,56` both occupy ten cells.
- **Test: right alignment pads on the left** — with `align = 'right'`.
- **Test: raw items size themselves in a slot** — `%S` inside a slot needs no declared width.
- **Test: a slot change splices without layout** — the cursor slot changes; spies on `layout.solve` and other segments' `fit` stay at zero.
- **Test: a background change falls back to a full draw** — and the line stays seamless.
- **Test: hiding a slot falls back to a full draw** — its transitions disappear.
- **Test: a volatile slot keeps its line memoised** — only the slot re-renders.
- **Test: variants in a slot are rejected** — with an error naming the segment.

### Definition of Done

- [x] Splicing produces exactly the string a full draw would, checked by comparing both in every splice test.

---

## M15 — Clicks

**Goal**: Segments and named chunks are clickable, dispatched to handlers with the clicked entry's value and context.

### Work items

#### M15.1 — Ids and markers

- **File**: `lua/seamline/click.lua`
- **Content / Logic** ([Clicks](design.md#clicks)):
  - At setup, assigns a stable integer id per handler: per segment, per named handler, per line overriding `on_click`.
  - `render.serialize` wraps a clickable segment's content, or a chunk with `click`, in `%<id>@v:lua.SeamlineClick@ … %X`, never around transition cells.
  - `_G.SeamlineClick(id, clicks, button, mods)` resolves the clicked window from `getmousepos().winid` (the current window under `laststatus=3`), the entry from the segment's scope and key, builds the scope context live, and calls the handler with `value`, `ctx` and `click`.
  - `click` decodes `mods` into booleans: `{ button, clicks, shift, ctrl, alt, meta, win }`.
  - Handlers run under `pcall`; every failure notifies.
  - `reset()` clears the ids.

### Tests

These drive clicks with `nvim_input_mouse` on the statusline row of a headless child ([Clicks](testing.md#clicks)).

- **Test: clicking a segment calls its handler** — with the entry's value.
- **Test: named chunks dispatch to their handler** — the diagnostics example of [Clicks](design.md#clicks): errors and warnings reach different handlers.
- **Test: transitions are not clickable** — a click on a chevron calls nothing.
- **Test: buttons and modifiers are decoded** — right click with shift gives `button = 'r'`, `shift = true`.
- **Test: the clicked window is identified** — under `laststatus=2`, clicking the inactive window's line passes its context.
- **Test: per-line on_click overrides** — the same segment dispatches differently in two lines.
- **Test: a failing handler notifies every time** — two failing clicks, two notifications.
- **Test: repeated setup reassigns ids** — clicks after a second `setup` reach the new handlers.

### Definition of Done

- [x] Click markers never change a line's width, verified against the same line without handlers.

---

## M16 — Window-local statuslines

**Goal**: Windows with their own `statusline` are left alone by default and taken over with `override_local = true`.

### Work items

#### M16.1 — Override

- **File**: `lua/seamline/init.lua`
- **Content / Logic** ([Draw](design.md#draw)): with `override_local`, sets `g:qf_disable_statusline = 1` and, on `BufWinEnter`, `FileType` and `TermOpen`, runs `setlocal statusline<` in windows whose local value is not seamline's; teardown removes the autocmds and leaves `g:qf_disable_statusline` as the user had it before.

### Tests

- **Test: local statuslines are respected by default** — a quickfix window keeps its own line.
- **Test: override takes over quickfix windows** — with `override_local = true`, seamline draws it and a line can match it with `when`.
- **Test: override takes over terminals** — a terminal whose local `statusline` was set.
- **Test: teardown restores the variable** — `g:qf_disable_statusline` returns to its prior value.

### Definition of Done

- [x] Both behaviours are covered on 0.12 and stable.

---

## M17 — Design coverage check

**Goal**: CI fails when a design section has no test or a test names a section that no longer exists.

### Work items

#### M17.1 — Checker

- **File**: `scripts/check_design_coverage.lua`
- **Content / Logic** ([Coverage of the design](testing.md#coverage-of-the-design)):
  - Run as `nvim -l`; parses `docs/design.md` headings into paths (`Layout/Priorities`), skipping the exempt list *Goals*, *Modules*, *Implementation order*, *Documentation and releases*, *Settled questions*.
  - Collects every case with `MiniTest.collect` over `tests/**/test_*.lua` and gathers `data.covers`.
  - Reports sections without tests and declarations naming missing headings; exits non-zero if either is non-empty.
- **File**: `Makefile` — `check-design-coverage` target.
- **File**: `.github/workflows/ci.yml` — `coverage` job.

### Tests

- **Test: an uncovered section fails** — on a fixture design and fixture tests.
- **Test: a stale declaration fails** — naming a removed heading.
- **Test: exempt sections need no test** — the five exempt headings pass uncovered.
- **Test: nested headings form paths** — `Pipeline/Async providers`.

### Definition of Done

- [x] `make check-design-coverage` passes on the repository, with tests declaring every section implemented so far.
- [x] Sections whose milestones are still pending are listed in the script as `pending` until they land, so the check can pass now and tightens as milestones complete; the list is empty by M21.
  Pending now: *Core segments* (M18, M19) and *Testing and performance* (M20).

---

## M18 — Core segments

**Goal**: `seamline.segments` provides the core segments except `git`, each tested against the editor state it reads, plus golden screenshots of complete lines.

### Work items

#### M18.1 — Factories

- **File**: `lua/seamline/segments/init.lua`
- **Content / Logic** ([Core segments](design.md#core-segments)): each factory `S.<name>(opts)` returns a segment specification, `opts` merged over the defaults with `vim.tbl_deep_extend('force', …)`.
- **Files**: `lua/seamline/segments/{mode,cwd,file,diagnostics,lsp,search,macro,showcmd,cursor,percent}.lua`
- **Content / Logic**:
  - `mode`: `scope = 'global'`, `on = 'ModeChanged'`, name and colour per mode from a table the user may override.
  - `cwd`: `scope = 'win'`, `on = 'DirChanged'`, adaptive: replaces `$HOME` by `~`, then abbreviates folders from the root to their first character, then drops leading folders behind `…`, always keeping the last component; monotone by construction.
  - `file`: `scope = 'buf'`, on `BufEnter`, `BufFilePost`, `BufModifiedSet`, `OptionSet` for `readonly`; adaptive path as `cwd`, plus modified and read-only markers.
  - `diagnostics`: `on = 'DiagnosticChanged'`, `vim.diagnostic.count(buf)`, one chunk per severity, named click handlers optional.
  - `lsp`: `scope = 'global'`, on `LspProgress`, `LspAttach`, `LspDetach`, value from `vim.lsp.status()`, `every = function(v) return v ~= '' and 100 or nil end` for the spinner.
  - `search`: on `CmdlineLeave` for `/` and `?`, `CursorMoved`, value from `searchcount{ maxcount = 0 }` under `pcall`, hidden without matches.
  - `macro`: on `RecordingEnter`, `RecordingLeave`; hidden unless recording.
  - `showcmd`: slot holding `{ raw = '%S' }`, volatile, with `showcmdloc = 'statusline'` left to the user.
  - `cursor`: slot, `on = { 'CursorMoved', 'CursorMovedI', 'ModeChanged' }`, line and virtual column, the selection size in visual mode.
  - `percent`: fixed `{ raw = '%p%%', width = 4 }`.

#### M18.2 — Golden screenshots

- **File**: `tests/helpers.lua`, `tests/test_golden.lua`, `tests/screenshots/`
- **Content / Logic** ([Golden screenshots](testing.md#golden-screenshots)): a representative line of core segments at three widths and a `laststatus=2` layout with an inactive window, in four-line children; cases skip unless `GOLDEN=1` or the Neovim version is the latest stable known to the suite; `UPDATE_SCREENSHOTS=1` passes `force = true`.

### Tests

- **Test: <segment> reads its state** — one set per segment, parametrised over the states listed above (each mode; deep, shallow and home paths; modified and read-only buffers; each severity; LSP progress via `nvim_exec_autocmds('LspProgress', …)` with `vim.lsp.status` stubbed; search counts and invalid patterns; recording; visual selections).
- **Test: cwd shortening is monotone** — for generated paths, wider targets never yield narrower content.
- **Test: lsp ticks only while busy** — the timer stops when progress ends, with the virtual clock.
- **Test: golden line at 120, 80 and 50 columns** — reference screenshots.
- **Test: golden inactive window under laststatus=2** — reference screenshot.

### Definition of Done

- [x] Every row of the core segment table except `git` has a factory and tests.
- [x] References are committed under `tests/screenshots/`.

---

## M19 — git segment

**Goal**: The `git` core segment shows the branch or detached HEAD asynchronously, keyed by directory.

### Work items

#### M19.1 — Provider

- **File**: `lua/seamline/segments/git.lua`
- **Content / Logic**:
  - `scope = 'win'`, `key = function(ctx) return ctx.cwd end`, `async = true`, `on = { 'DirChanged', 'FocusGained', 'BufWritePost', { 'User', pattern = 'GitHead' } }`, `throttle = 5000`.
  - Runs `git symbolic-ref --short -q HEAD` with `vim.system{ cwd = ctx.cwd }`, falling back to `git rev-parse --short HEAD` as `HEAD detached at <sha>`; outside a repository delivers `nil`; returns the `vim.system` object as the cancel handle.
  - Variants: icon and branch, then icon only.

### Tests

These run against a repository created in the test process's temporary `HOME` with `GIT_CONFIG_NOSYSTEM=1` ([Hermeticity](testing.md#hermeticity)).

- **Test: shows the branch** — on `main`.
- **Test: shows a detached HEAD** — after `git checkout --detach`.
- **Test: hides outside a repository** — no error recorded.
- **Test: follows a directory change** — the [Async providers](design.md#async-providers) regression with real `git`.
- **Test: windows in one repository share a run** — one process for two windows.
- **Test: shrinks to its icon** — at a narrow budget.

### Definition of Done

- [x] `git` tests pass on Linux and macOS CI.

---

## M20 — Benchmarks

**Goal**: `make bench` measures the design's budgets, and `make bench-compare` produces the table performance-sensitive changes must attach.

### Work items

#### M20.1 — Harness

- **File**: `bench/line.lua` — fifteen segments from the core library with fake values, at a fixed width ([Benchmarks](testing.md#benchmarks)).
- **File**: `bench/run.lua`
- **Content / Logic**: run with `nvim --headless --clean -l`; scenarios memo hit, slot splice, full draw, layout, narrow layout; warm-up, then batches; median and 95th percentile in µs, the budget, pass or fail; Neovim version, LuaJIT version, CPU model; exits non-zero when a median exceeds its budget ([Testing and performance](design.md#testing-and-performance)).
- **File**: `scripts/bench_compare.sh` — checks `BASE` out into a temporary `git worktree`, runs both, prints one Markdown table with base, change and difference per scenario.
- **File**: `Makefile` — `bench`, `bench-compare`.

### Tests

- **Test: the bench line is a valid configuration** — `spec.normalize` accepts it and it draws seamless.
- **Test: every scenario exercises its path** — spies confirm that the memo-hit scenario hits, the splice scenario splices, and the full-draw scenario lays out.

### Definition of Done

- [x] `make bench` meets every budget on the author's machine; the numbers are recorded in the commit body.
  Meeting the budgets took a round of work on the draw path, which the design's [Cache](design.md#cache) now describes.
- [x] `make bench-compare BASE=HEAD~1` prints a table.

---

## M21 — Help and README

**Goal**: Users can install and configure seamline from `:h seamline` and the README; the repository is ready for `v0.1.0`, tagged once seamline replaces galaxyline in the author's configuration.

### Work items

#### M21.1 — Help file

- **File**: `doc/seamline.txt`
- **Content / Logic** ([Documentation and releases](design.md#documentation-and-releases)): installation, `setup`, line fields, segment fields, content and styles, priorities with one example, async providers, slots, clicks, core segments, `seamline.invalidate`, `:checkhealth seamline`; tags `seamline-*`.

#### M21.2 — README and CI

- **File**: `README.md` — purpose, one screenshot, quick start with lazy.nvim, link to `:h seamline`.
- **File**: `.github/workflows/ci.yml` — the `lint` job runs `nvim --headless -c 'helptags doc' -c 'qa'` and fails on any error.

### Tests

- **Test: every help tag resolves** — `:help seamline` and each `seamline-*` tag open without error in a child.
- **Test: the README quick start runs** — its configuration block, extracted from `README.md`, is accepted by `spec.normalize` and draws.

### Definition of Done

- [ ] `:h seamline` documents every public field and function.
- [ ] The `pending` list of `check-design-coverage` is empty.
- [ ] `v0.1.0` is not tagged in this milestone; it follows the switch from galaxyline.
