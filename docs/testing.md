# seamline.nvim testing and benchmarking

Status: draft, 2026-12-02.

## Goals

- Every behaviour `docs/design.md` documents is covered by a test, and CI checks that no section is left uncovered.
- Tests are hermetic: a test's outcome depends only on the repository at the commit under test and the pinned dependencies, never on the user's configuration, the machine, the network, the wall clock, or other tests.
- The suite stays fast enough not to slow development: under 20 seconds for a full run, locally and on GitHub's free runners.
- Performance is measured locally against the design's budgets, and changes to the draw path report their numbers for review.

## Framework

Tests use [mini.test](https://github.com/nvim-mini/mini.test), the standalone module, pinned to a release tag.
It provides test sets with hooks and parametrisation, expectations, a stdout reporter for headless runs that exits non-zero on failure, and a managed *child* Neovim that a test drives over RPC.

What mini.test does not provide is parallel execution, which its own documentation lists as a deliberate omission.
The suite does not need it yet; **When to parallelise** says when it will, and where the runner will live.
Everything specific to seamline — statusline inspection, the virtual clock, fake providers — lives in this repository's `tests/helpers.lua`.

## Layers

| Layer | Runs in | Covers |
|---|---|---|
| Unit | The file's own test process | Pure modules on plain data: `layout`, `transition`, `render` (escaping, chunk merging, the `fit` memo), `spec` (validation and every rejection the design names) |
| Integration | A child Neovim, fresh per case | Draw, cache keys, memo, display records, scheduling, async lifecycle and retries, highlights, `override_local`, clicks |
| Segment | A child Neovim, fresh per case | Each core segment against the editor state it reads; `git` against a temporary repository |
| Golden | A child Neovim, fresh per case | A handful of complete lines compared with reference screenshots |

Pure modules are tested in-process because they touch no editor state, which makes them hermetic without a child and keeps the bulk of the cases cheap.
Anything that draws, schedules or reads editor state gets a child of its own, restarted before every case, so no case can observe another's windows, autocmds, timers or caches.

### Asserting on lines

Integration tests do not compare raw statusline strings, which encode highlight group names and would break on every internal change.
`H.cells(win)` evaluates a window's statusline with `nvim_eval_statusline{ highlights = true }` and resolves each highlight to colours, returning one record per cell: its text, `fg`, `bg` and attributes.
Expectations are written over cells, such as "the cell after `cwd` is `` with `fg` = `cwd`'s background and `bg` = `lsp`'s".

`H.expect_seamless(cells)` asserts the design's central guarantee directly: every transition cell is inked with the background of its owner and drawn over the background of its other neighbour, or over `fill`.
Every integration test that draws a line runs it in addition to its own expectations, so the guarantee is checked in every configuration the suite produces, not only in tests written for it.

### Golden screenshots

Golden tests compare a few complete lines with reference screenshots: the author's line at three widths, and a `laststatus=2` layout with an inactive window.
mini.test automates them with `child.get_screenshot()` and `MiniTest.expect.reference_screenshot()`:

1. The first run of a golden case finds no reference and writes one, `tests/screenshots/<file> <case>`, from what the child displays.
2. Every later run compares the child's screen with it, cell by cell, and fails on any difference, printing both.
3. A reference is plain text, a grid of the characters on screen followed by a grid of attribute codes, so it is committed with the test and reviewed as an ordinary diff.
4. `UPDATE_SCREENSHOTS=1 make test` rewrites the references of the cases it runs, which `tests/helpers.lua` passes to mini.test as `force`; the diff then shows what changed.

CodeCompanion's suite works this way, with fifteen references (codecompanion.nvim @ 2026-11-28, `eeeb545`, `tests/screenshots/`).

Two limits shape how goldens are used.
Attribute codes name *distinct* attributes in order of appearance, not colours, so a screenshot shows that a transition differs from its neighbours, not that it has the right colour; colour correctness is what `H.cells` and `H.expect_seamless` check.
A screenshot also captures Neovim's own rendering of the screen, which may change between releases, so golden cases run only against the latest stable release and are skipped on older ones.
Children for golden cases start at four lines, enough for a buffer line and the statusline, so a reference holds little that seamline does not draw.

### Time

Debounce, throttle, `every`, retry delays and timeouts make behaviour depend on time, and a test that sleeps is both slow and flaky.
The design therefore routes all timing through `seamline.clock`, a module providing `now()` and timers.
Tests replace it with a virtual clock: `H.advance(ms)` moves time forward and fires the timers that come due, in order, so a test of "two retries at 1 and 3 seconds" runs in microseconds and the same way every time.
`H.settle()` then runs the event loop until no scheduled callback remains, so effects of `vim.schedule` are visible before the next expectation.

### Async providers

Async tests use fake providers created by `H.fake_provider()`, which record each call with its context and let the test complete a run explicitly, with a value, an error, or not at all.
Every state and transition of the design's async state diagram is one parametrised case, and so is every rule around it: one run at a time, delivery of outdated values, the hybrid start from invalidation and from draw, and the context being built when a run starts rather than copied from the last draw.
The context rule gets a dedicated regression case that reproduces the trap the design describes: change directory, let the git run start, and expect the branch of the new directory, not of the old.

### Clicks

A click on a statusline reaches its handler in a headless child, without a UI attached: `nvim_input_mouse` on the statusline row calls the `%@` function with the expected arguments, and `getmousepos().winid` names the clicked window.
Click tests therefore exercise the real path, from the generated markers through `SeamlineClick` to the handler.

### Properties

Layout and transitions are also tested on generated input: lines of random segments, widths, priorities and backgrounds, under random budgets, from a fixed seed so a failure is reproducible.
Each generated case checks invariants the design implies: the line fits its budget or everything up to the top level is hidden; layout of the same input is identical when repeated; no transition borders a hidden segment; and `H.expect_seamless` holds.
`SEED=<n>` reruns a reported failure.

## Hermeticity

| Source of variation | How it is removed |
|---|---|
| User configuration and plugins | Children start with `--clean`, test processes with `--clean -u tests/init.lua`, which adds only the repository and the pinned dependencies to `runtimepath` |
| User data and state | Each test process gets its own temporary `XDG_CONFIG_HOME`, `XDG_DATA_HOME`, `XDG_STATE_HOME`, `XDG_CACHE_HOME` and `HOME`, removed afterwards, and `-i NONE` |
| Dependencies | mini.test is cloned into the ignored `deps/` at a commit pinned in the `Makefile` |
| Colour scheme | Tests define their own highlight groups and set `termguicolors`; they never rely on a built-in scheme, which changes between Neovim releases |
| Screen | Children start at 80×24, with options a test needs set explicitly |
| Time | The virtual clock |
| External processes | Only the `git` segment's tests spawn one, against a repository created in the test process's temporary `HOME`, with `GIT_CONFIG_NOSYSTEM=1` |
| Network | Never used |
| Other tests | A fresh child per case, and a separate test process per file |

## Running the suite

`make test` runs `scripts/test.sh`, which runs each test file, `tests/**/test_*.lua` or those named by `FILES=`, in a fresh headless Neovim of its own, one after another:

1. Each file gets a new temporary environment as described above, removed when the file finishes.
2. Each process runs `MiniTest.run_file()` with the stdout reporter, which exits non-zero when a case fails.
3. A file that exceeds `TIMEOUT`, 60 seconds by default, is killed and reported as hung, so a deadlocked test fails the run instead of stalling it.
4. The script ends with a summary of failed and hung files and the total wall time, and exits non-zero if any file failed or hung.

A process per file costs one Neovim start, about 130 ms, and buys isolation between files at the level that matters for unit tests, which share their process's module state.
Cases within a file are sequential; their isolation comes from the fresh child per case.

### When to parallelise

The suite must finish within **20 seconds** on a developer machine; beyond that it slows development and is a problem to fix.
At about 130 ms per fresh child, that leaves room for roughly 150 integration cases besides the unit tests, which is expected to last well into the implementation, so no parallel runner is built yet.
The total time `make test` prints is what tells when the limit is near.

When it is, the planned remedy is a parallel runner in `nvu.nvim`, shared with other repositories that use mini.test.
It keeps the per-file process and environment of `scripts/test.sh` and runs up to `JOBS` files at once, printing each file's report as one block when it finishes so parallel output never interleaves.
`JOBS` defaults to the number of CPUs minus one, and at least one, so a full run leaves a core to the rest of the system and the editor stays responsive while it runs.
Because every file already runs in its own process and environment, switching to it changes how files are scheduled, not what a test can observe.
Before that, a slow suite is first examined for cases that start a child without needing one, and a file that dominates the time is split along the design's subsections.

`make test FILES=tests/test_layout.lua` runs one file.

## Coverage of the design

This is coverage of the *design*, not of code: it checks that every documented behaviour has a test, which code coverage cannot, since a line of code can run in a test that never checks what it does.
Code coverage is not measured for now; collecting it would mean loading luacov in every child and merging the results across processes, which is not worth it before the suite exists.

Each test set declares the design sections it covers, by heading path, in mini.test's `data` field:

```lua
local T = MiniTest.new_set{ data = { covers = { 'Layout/Priorities', 'Layout/Examples' } } }
```

`make check-design-coverage` collects every case, gathers the declared sections, and compares them with the headings of `docs/design.md`; it fails when a section has no test or a declaration names a heading that no longer exists, so renaming a section in the design forces the tests to follow.
A section counts only when its normative statements are tested, which review checks and the convention below makes visible: a case's name states the rule it verifies, in the design's words where possible, so a failing case reads as a broken rule.

Sections that state no testable behaviour are exempt, by an explicit list kept in the script: *Goals*, *Modules*, *Implementation order*, *Documentation and releases* and *Settled questions*.
The list names headings rather than patterns, so a new heading always needs either a test or a deliberate addition to the list, which review sees.

Every example the design gives is a test as it stands: the worked layout examples, the per-line overrides, the diagnostics segment, the click handlers.
When an example in the design changes, its test changes with it.

## Continuous integration

GitHub Actions runs on every push to `main` and every pull request; GitHub's runners are free for public repositories.

| Job | What it runs |
|---|---|
| `test` | `make test` on Ubuntu against Neovim 0.12 (the oldest supported release, at its latest patch) and the latest stable release, and on macOS against the latest stable release |
| `lint` | StyLua in check mode, and LuaLS type checking of `lua/` |
| `coverage` | `make check-design-coverage` |

Nightly builds are not tested: their regressions are Neovim's to fix, and failures there would block work on seamline for reasons outside it.
`deps/` is cached, keyed on the pinned commits, and a newer push to the same branch cancels the run in progress.

## Benchmarks

`make bench` measures two pinned lines in a hermetic headless Neovim set up like a test process, both with fake values so a measurement depends only on seamline's own work.

The baseline, `bench/line.lua`, is fifteen segments built from the core segments at a width that fits them all, and it is the line the design's budgets are held to:

| Scenario | Measures |
|---|---|
| Memo hit | A draw with every version unchanged |
| Slot splice | A draw after the cursor slot's value changed |
| Full draw | A draw after a non-slot value changed: `fit`, layout, transitions, concatenation |
| Layout | `seamline.layout` alone on the same line, isolating it from rendering |
| Narrow layout | Layout at a budget that sheds and refills at several levels |

The rich line, `bench/rich.lua`, is modelled on a real configuration: two lines chosen by `when`, `hl` functions, a slot, an adaptive breadcrumb of styled chunks, a custom transition, and several segments that change on every cursor move.
Its scenarios, *Rich memo hit*, *Rich cursor move* and *Rich narrow layout*, have no budgets: they show what a realistic line costs, so a change that makes it markedly slower is noticed, but a richer line is allowed to take longer than the baseline.

Both lines are pinned, because numbers recorded in commits are only comparable while the lines stay the same.
Each has a name and a version that every report prints; a change to a line, however small, bumps its version and is a commit of its own.

Each scenario is warmed up, then timed over many iterations; the report gives the median and 95th percentile per operation in microseconds, the budget, and whether it is met, followed by the lines' names and versions, the Neovim version, the LuaJIT version and the CPU model.
`make bench` exits non-zero when a median of the baseline exceeds its budget.

`make bench-compare BASE=<ref>` checks `<ref>` out into a temporary worktree and measures it and the working tree with the working tree's harness and lines, so only seamline's own code differs, and prints one Markdown table with the base, the change and the difference per scenario, ready to paste into a pull request.

Benchmarks run locally, not in CI: shared runners are too noisy to measure microseconds, and the numbers are meant to be compared on one machine, before and after a change.
The obligation to report them is a review rule; see `AGENTS.md`.

## Implementation

Building the harness is part of the first implementation step, before the code it tests:

1. `tests/init.lua`, `tests/helpers.lua` (cells, seamless check, virtual clock, settle, fake providers, child setup), `scripts/test.sh`, the `Makefile` targets, and the CI workflow.
2. Unit tests alongside each pure module, then integration tests alongside the draw path.
3. `make check-design-coverage`, once the first sections are covered.
4. `make bench` and `make bench-compare`, with the core segments in the fourth implementation step.
5. The parallel runner in `nvu.nvim`, only once the suite approaches 20 seconds.
