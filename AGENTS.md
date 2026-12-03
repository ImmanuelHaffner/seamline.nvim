# AGENTS.md

Guidance for coding agents working in this repository.

## Project

seamline.nvim is a statusline plugin for Neovim, written in Lua; its Lua namespace is `seamline` (`require'seamline'`).
Its defining property is that transitions between segments (chevrons, slants, half circles) are coloured correctly by construction, however segments appear, disappear, or shrink with the window width.
Around that it provides segment caching keyed by scope, event- and timer-driven refresh with debouncing and throttling, async providers, and priority-based shrinking.

The design is complete and implementation follows `docs/impl-plan.md`.

- `docs/design.md` is the design and the source of truth for the implementation.
  It is self-contained: it must make sense without any other document.
  Change it before or together with the code it governs, never after.
- `docs/testing.md` designs the test harness, the CI workflow and the benchmarks.
- `docs/impl-plan.md` breaks the implementation into milestones, each with its files, tests and Definition of Done; it says what to build next.
  Milestone labels (`M0`, `M1`, …) belong to the plan alone: never use them in code, comments, test names, commit messages or pull requests.
- `docs/investigation.md` records the survey that motivated the project: the predecessor setup, the prior art, and measurements.
  It is a chronological log; append timestamped sections rather than editing earlier ones.
  The design never cites it.

## Development

The working copy is loaded by lazy.nvim with `dev = true`, so it is lazy's plugin directory itself and edits take effect on the next Neovim start.
The consuming configuration gates the spec with `cond`, not `enabled`: lazy treats a disabled plugin as unused and `:Lazy clean` would delete this working copy.

Target Neovim 0.11 or later.

## Conventions

### Commits

Use [Conventional Commits](https://www.conventionalcommits.org/): `<type>(<scope>)<!>: <subject>`.
Scopes follow the modules in `docs/design.md` (`spec`, `cache`, `scheduler`, `render`, `layout`, `transition`, `hl`, `click`, `segments`), plus `docs`, `test` and `ci`.

Commit with `git commit -e -m "<subject>" -m "<body>"`, so the message opens in an editor for review before it is saved.
Commits are GPG-signed; never bypass signing.

### Lua

- Maximum line width 120 columns.
- `require 'module'` for simple requires, the form StyLua produces.
- Prefer `vim.api.*` over Vimscript.
- Annotate public functions and types with LuaCATS (`---@param`, `---@class`).
- Modules return a table `M`; no globals beyond what `v:lua` evaluation of the statusline requires.
- Keep decision logic (layout, transitions, scheduling policy) in pure modules that take plain data, so it is testable headless without a UI.

### The hot path

The function the `statusline` option evaluates runs for every window on every redraw.
It may read caches, compute the layout, and concatenate; it must never spawn processes, perform I/O, or call a provider whose cached result is still valid.
`docs/design.md` states the exact invariant; any change that weakens it needs a design change first.

### Performance-sensitive changes

Code is performance-sensitive when it runs while Neovim evaluates the statusline: `draw` and its memo, cache lookups, `render` and `fit`, `layout`, `transition`, highlight resolution, and slot splicing.
A commit or pull request that changes such code must include the output of `make bench-compare BASE=<the base it builds on>`, run on one machine, so reviewers can check the numbers against the budgets in `docs/design.md`.
Paste the table into the pull request description, and into the commit body when the commit stands alone.
A change that exceeds a budget is not merged; a change that stays within budget but slows a scenario by more than 10% says why the cost is worth it.

### Markdown

Never hard-wrap prose.
Put each sentence on its own line, and use newlines otherwise only between paragraphs, around headings, tables and code fences, and between list items.

### References

Code comments and documentation explain constraints in their own words instead of pointing at notes, issues, or decision labels a reader cannot reach.
Pin claims about other repositories' code to a commit: repository, date, and SHA.

## Testing

Tests use [mini.test](https://github.com/nvim-mini/mini.test), run through `make test`, one Neovim process per file; `docs/testing.md` describes the layers, the helpers and the rules that keep tests hermetic.

- Every behaviour the design documents needs a test, and every test set declares the design sections it covers (`make check-design-coverage` enforces both directions).
- A case's name states the rule it verifies.
- Tests never sleep: time comes from the virtual clock, async results from fake providers.
- Anything that touches editor state runs in a fresh child Neovim per case.

A full run must stay under 20 seconds on a developer machine; when it approaches that, speeding it up comes first (see `docs/testing.md`).

`make test FILES=<file>` runs one file, and `SEED=<n>` reproduces a property-test failure.
