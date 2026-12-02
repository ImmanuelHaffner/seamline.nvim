# AGENTS.md

Guidance for coding agents working in this repository.

## Project

seamline.nvim is a statusline plugin for Neovim, written in Lua; its Lua namespace is `seamline` (`require'seamline'`).
Its defining property is that transitions between segments (chevrons, slants, half circles) are coloured correctly by construction, however segments appear, disappear, or shrink with the window width.
Around that it provides segment caching keyed by scope, event- and timer-driven refresh with debouncing and throttling, async providers, and priority-based shrinking.

The project is in its design phase; there is no code yet.

- `docs/design.md` is the design and the source of truth for the implementation.
  It is self-contained: it must make sense without any other document.
  Change it before or together with the code it governs, never after.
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
- `require'module'` for simple requires.
- Prefer `vim.api.*` over Vimscript.
- Annotate public functions and types with LuaCATS (`---@param`, `---@class`).
- Modules return a table `M`; no globals beyond what `v:lua` evaluation of the statusline requires.
- Keep decision logic (layout, transitions, scheduling policy) in pure modules that take plain data, so it is testable headless without a UI.

### The hot path

The function the `statusline` option evaluates runs for every window on every redraw.
It may read caches, compute the layout, and concatenate; it must never spawn processes, perform I/O, or call a provider whose cached result is still valid.
`docs/design.md` states the exact invariant; any change that weakens it needs a design change first.

### Markdown

Never hard-wrap prose.
Put each sentence on its own line, and use newlines otherwise only between paragraphs, around headings, tables and code fences, and between list items.

### References

Code comments and documentation explain constraints in their own words instead of pointing at notes, issues, or decision labels a reader cannot reach.
Pin claims about other repositories' code to a commit: repository, date, and SHA.

## Testing

Tests will use [mini.test](https://github.com/echasnovski/mini.nvim), run headless through `make test`.
