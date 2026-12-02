# Investigation: a statusline to replace galaxyline

A chronological log of the survey behind seamline.nvim.
Append new timestamped sections; do not rewrite earlier ones.

## 2026-12-01 16:10 — Requirements, predecessor, prior art

### Requirements

The statusline must make it easy to add, order and colour segments, and must support:

- Conditional (optional) segments, such as git information only inside a repository.
- Correctly coloured transitions between adjacent segments, including when optional segments are absent.
- Hiding segments by priority, least important first, when the line is too narrow.
- Refresh on events, including `User` events with patterns.
- Refresh on timers ("every 5 seconds").
- Caching, so that an expensive segment (git status) does not rerun on every redraw.
- Debouncing of expensive refreshes.
- Speed.

The colouring requirement is the one that motivates the project.
A segment that ends in a space or a full block is easy to colour.
A transition glyph such as a chevron (``), triangle, half circle (``) or diagonal (`🮞`) is drawn with one segment's background as its ink and the other's as its background, so its highlight depends on *both* neighbours.
With conditional segments, the neighbour is not known until the line is assembled.

### Predecessor: galaxyline

**Verified in `glepnir/galaxyline.nvim`** (2023-01-08, `20f5f75`), the last commit; the repository is unmaintained.
1,126 lines of Lua, 250 of them in `lua/galaxyline.lua`.

How it works:

- `load_section` builds the line as a string of one `%#Galaxy<Name>#%{luaeval(...)}` item per component and assigns it to `vim.wo.statusline` of the current window; `WinLeave` swaps in the inactive variant.
  The rebuild runs on a fixed event list (`BufEnter`, `WinEnter`, `FileType`, `ColorScheme`, …) plus each component's `event`, through a `uv.new_async` handle.
- A component's `condition` is evaluated only during that rebuild, so a condition that changes between rebuilds shows a stale result until the next one.
- Each provider runs inside `%{…}` on every redraw; galaxyline caches nothing.
  `%{…}` without the inner `%` does not re-parse its result, so a provider cannot emit highlights.
- Separators are a static string with a static highlight per component: `hi_tbl[sgroup]` is filled once from `separator_highlight` and never recomputed.
  The separator's colours are therefore hard-coded to whichever neighbour the author expected.
- The highlight group is named after the component, so a component name is global across sections; one component cannot appear twice with different colours.
- There is no width handling at all.
- The inactive line is selected only by filetype (`short_line_list`).

### The galaxyline configuration being replaced

**Verified in `ImmanuelHaffner/neovimrc`** (2026-06-13, `42a03eb`), `lua/plugins/galaxyline.lua`, 658 lines.
At the time of the survey the session ran with `laststatus=3` and `cmdheight=0`.

Segments, left: Remote (SSH or client-server host, aliased for Arca devboxes), Cwd (shortened), ViMode (mode name and colour, plus the toggleterm number), showcmd (`%S`, shown only in some modes), macro recording, LSP (progress messages from `lsp-status.nvim` followed by the `nvim-navic` breadcrumb, with per-kind icon colours), and a background filler.
Right: git branch, AsyncRun status, search count, buffer "oddities" (trailing whitespace, mixed indentation, non-ASCII), cursor position (line, virtual column, byte column when they differ, and the selection size in visual mode), and a percentage behind a two-glyph diagonal transition (`🮞🮜`).
A short variant serves `neo-tree`.

Workarounds the configuration had to invent, each a requirement in disguise:

- **Highlights from providers.** Because `%{…}` cannot carry highlights, LSP, git and showcmd return `''` from `provider` and smuggle `%{%luaeval(...)%}` into `separator`, which galaxyline inserts verbatim.
  Helpers live on a private `gl._mysection` table so that `luaeval` can reach them.
- **Highlights created while drawing.** The ViMode provider runs `:hi Galaxy<name> guibg=…` on every redraw, and the LSP provider runs `:hi LSPSeparatorEnd …` likewise.
  The navic icon groups are created once, guarded by `hlexists`, and never follow a colour-scheme change.
  Two ViMode components with distinct names exist only because the group is named after the component.
- **Hand-wired transitions.** Every separator names its neighbour's colour: `MacroRecording` assumes `gray` follows it, `Background` assumes `gray3 → gray`, LSP closes itself with an inline `gray3 → gray` group.
  When an optional segment is absent, its neighbours' transitions are wrong — the original pain point.
- **Hand-rolled width hiding.** LSP hides itself when `status:len() + branch:len() + 30 > vim.o.columns`; git info has three tiers (full, icon only, hidden) against a caller-supplied `min_width`.
  Both use byte length rather than display width and the editor width rather than the window width, and the magic numbers encode the other segments' expected sizes.
- **Async with caching and rate limiting, for git.** The branch comes from `vim.system` (`git symbolic-ref`, falling back to `git rev-parse` for a detached HEAD), guarded by an in-flight flag.
  Refreshes go through a 5-second timer that is restarted on every call, the first call running immediately: a leading-edge call plus one trailing call after 5 s of quiet.
  Triggers are `FocusGained`, `DirChanged`, `SessionLoadPost`.
- **Event-driven per-buffer caching, for oddities.** A scan with `search()` on `InsertLeave`, `TextChanged`, `BufEnter`, `BufWritePost`, cached per buffer and keyed on `changedtick`, dropped on `BufDelete`.
- **Coalesced redraws.** `load_galaxyline` is wrapped so that calls within one event-loop tick collapse into a single `vim.schedule`d rebuild.
- **External redraw triggers.** `RecordingEnter`/`RecordingLeave`, `User statusline`, AsyncRun's `g:asyncrun_exit`, and the `zen()` keymap in `lua/keymap.lua`, which also clears a `search_active` flag set on `CmdlineEnter` for `/` and `?`.
- **Escaping.** LSP progress percentages need `%%%%` because the string passes through two layers of statusline parsing.
- **Repeated work per redraw.** The search segment calls `searchcount{ recompute = 1 }` twice per redraw, once in `condition` and once in `provider`; cursor position calls `getpos`, `virtcol` and, in visual mode, `wordcount()`.

`lsp-status.nvim` is effectively dormant (last commit 2022-08-03, `54f48eb`); Neovim provides `vim.lsp.status()` and the `LspProgress` event since 0.10.

### Heirline

**Verified in `rebelot/heirline.nvim`** (2025-05-23, `fae936a`).
1,592 lines of Lua including tests; the core is `lua/heirline/statusline.lua` at 617.
The last functional change was release 1.0.8 on 2025-04-13; the project is stable but quiet.

- One global entry point: `vim.o.statusline = "%{%v:lua.require'heirline'.eval_statusline()%}"`.
- Components form a tree with metatable inheritance (`condition`, `init`, `hl`, `provider`, children, `fallthrough = false` for switch-like selection, `on_click`).
- **Caching.** A component with `update` (events, events with `pattern` and `callback`, or a predicate) stores its rendered string in `_win_cache`, keyed by window *number* rather than window ID and cleaned up by the tab's window count.
  An `update` autocmd clears the whole cache table, every window at once.
  `condition` runs before the cache lookup, so conditions are evaluated on every redraw.
  Components without `update` are re-evaluated on every redraw.
- **Flexible components.** `flexible = <priority>` marks a component whose children are progressively shorter alternatives.
  After the whole line has been evaluated, `expand_or_contract_flexible_components` measures it with `nvim_eval_statusline(...).width` and re-evaluates individual components with their next child, lowest priority first, until it fits.
  The budget is `vim.o.columns` under `laststatus=3`, else the current window's width.
- **Transitions.** Highlights are merged down the tree at evaluation time; `utils.surround` wraps a component in delimiters coloured against an implied background.
  Nothing tracks the previously *rendered* sibling, and because contraction happens after evaluation, a neighbour's transition was computed against a component that may since have shrunk or vanished.
- No timers, no debouncing, no async contract.

### Lualine

**Verified in `nvim-lualine/lualine.nvim`** (2026-05-31, `221ce6b`).
7,809 lines of Lua.

- Six fixed sections, `a` to `z`, holding components with `cond`, `color`, `separator`, `fmt`.
- **Transitions are solved, by string post-processing.** Components emit placeholders `%z{sep}` and `%Z{sep}`; `apply_transitional_separators` in `lua/lualine.lua` then scans the finished string, tracks the last `%#group#` seen, and replaces each placeholder with the separator coloured from the groups on either side.
  `draw_section` in `lua/lualine/utils/section.lua` additionally strips the separator of a section's last component, and of components whose neighbour sets its own colour, and drops empty components.
  The code is candid about its fragility (`-- TODO Clean this up this does lots of messy stuff.`, and an edge case under `%=` described as "dumb").
  The principle — resolve transitions after the visible set is known — is right; doing it by scanning strings is what makes it brittle.
- **Refresh** is a timer per place (statusline, tabline, winbar; 100 ms by default) plus an event list, feeding a queue processed every `refresh_time` (16 ms).
  Every component is re-evaluated on every refresh; caching is left to individual components.
- **Width** is handled only through per-component `cond` and `fmt`; there is no priority-based hiding.

### Others

- `windwp/windline.nvim` (2025-10-22, `2e83922`): components with a minimum window `width`, an `interval` for animations, and opt-in per-buffer cache components.
  A smaller, less maintained Heirline; transitions are manual.
- `famiu/feline.nvim`: archived (last commit 2023-09-20, `3587f57`).
- `nvim-mini/mini.statusline` (2026-11-20, `5b71f19`), `sschleemilch/slimline.nvim` (2026-08-03, `6c91c73`), `tamton-aquib/staline.nvim` (2024-06-02, `d337bc9`): opinionated layouts with per-component `trunc_width`, not toolkits for custom segments.
- `nvimdev/modeline.nvim`, by galaxyline's author: not inspected.

### Measurements

Neovim 0.12.6, single calls averaged over 20,000 iterations (2,000 for `nvim_set_hl`):

| Operation | Cost |
|---|---|
| `nvim_eval_statusline` on a ~60-column string with highlights and `%l,%c` | 1.5 µs |
| `nvim_strwidth` on a ~20-column string with Nerd Font glyphs | 0.14 µs |
| `table.concat` of 20 parts | 0.08 µs |
| `nvim_set_hl` | 2.5 µs |

`nvim_eval_statusline` is cheap enough to measure each segment whenever its content changes, which an earlier estimate in this survey had ruled out; it is still too costly to repeat per segment on every redraw of every window.
`nvim_set_hl` is cheap per call, but each call invalidates highlight state and can trigger redraws, so groups belong in a cache, never on the draw path.

### Conclusion

No existing plugin meets every requirement.
Heirline is closest, but its contraction-after-evaluation order makes transitions with optional or shrinking neighbours unreliable, and it leaves timers, debouncing and async to the user.
Lualine gets transitions right in principle but polls every component and has no priority-based hiding.

Estimated effort for a purpose-built plugin: 1,000 to 1,500 lines including tests, about a week, of which porting the existing segments is a large but mechanical share.
The decision was to build it: seamline.nvim.
