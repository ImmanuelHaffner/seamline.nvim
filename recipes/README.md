# 🍳 seamline recipes

Ready-made lines and segments for [seamline.nvim](../README.md), to use as they are, to compose into a line of your own, or to copy and adapt.

Every recipe is a plain Lua file that returns a table: a line recipe returns the options of `setup`, a segment recipe one segment specification.
Recipes use only seamline's public interface, and each one is tested, but they are examples rather than API: they are not covered by semantic versioning and may change in any release, so copy one into your configuration when you want it to stay as it is.
Colours are [Nord](https://www.nordtheme.com) throughout; each file names its colours at the top.

The images are drawn from the recipes themselves with stub values, by `make screenshots`; icons from a Nerd Font are drawn as dots.

## 📖 Contents

- [🧑‍🍳 Using recipes](#-using-recipes)
- [🧱 Lines](#-lines)
  - [⚡ Powerline](#-powerline)
  - [🫧 Bubbles](#-bubbles)
  - [📐 Slanted](#-slanted)
  - [🪶 Minimal](#-minimal)
  - [🌐 Global](#-global)
  - [🪟 Special windows](#-special-windows)
- [🧩 Segments](#-segments)
  - [🔤 Encoding](#-encoding)
  - [🏷️ Filetype](#️-filetype)
  - [↹ Indent](#-indent)
  - [🚩 Options](#-options)
  - [🧠 LSP clients](#-lsp-clients)
  - [🌿 Git status](#-git-status)
  - [➕ Gitsigns](#-gitsigns)
  - [📝 Words](#-words)
  - [📜 Scrollbar](#-scrollbar)
  - [🕑 Clock](#-clock)
  - [🛰️ Remote](#️-remote)
  - [💤 Lazy updates](#-lazy-updates)
  - [🅽 Compact mode](#-compact-mode)
- [🧪 Writing a recipe](#-writing-a-recipe)

## 🧑‍🍳 Using recipes

**Copy** a file into your configuration, for instance as `lua/statusline.lua`, change what you like, and pass it to `setup`:

```lua
require('seamline').setup(require 'statusline')
```

**Load** a recipe in place from the installed plugin, which follows the recipe as it changes:

```lua
local function recipe(name)
    return dofile(vim.api.nvim_get_runtime_file('recipes/' .. name .. '.lua', false)[1])
end

require('seamline').setup(recipe 'lines/powerline')
```

**Compose** a line from a line recipe and segment recipes, since a line recipe is an ordinary table:

```lua
local opts = recipe 'lines/powerline'
opts.segments.encoding = recipe 'segments/encoding'
opts.segments.gitsigns = recipe 'segments/gitsigns'
local main = opts.lines[#opts.lines] -- the last line draws every window the others leave
table.insert(main.left, 'gitsigns')
table.insert(main.right, 1, 'encoding')
require('seamline').setup(opts)
```

A segment recipe gives up its width at the `priority` and `shrink` it declares, so set them to taste when you add it to a line: `opts.segments.encoding.priority = 60`.
Any field can be overridden for one line only with a line entry such as `{ 'encoding', hl = { bg = '#3b4252' } }`.

## 🧱 Lines

Each line is drawn at 110, 80 and 52 columns, so you can see what it gives up first.

### ⚡ Powerline

Chevrons between segments, the mode, branch and file on the left, a macro being recorded in the centre, and language server progress, diagnostics, search matches and the position on the right.
Inactive windows draw a dimmed line of the file and the cursor.
The file shortens at level 30, long before it would be hidden at 90, so the path gives way before the diagnostics do.

<img src="images/lines/powerline.svg" alt="The powerline line at 110, 80 and 52 columns, and its inactive line">

[`lines/powerline.lua`](lines/powerline.lua)

### 🫧 Bubbles

Rounded segments on the editor's background, with `edges = true` so the outermost segments are rounded too.
The gaps between the groups show the fill, which here is the editor's background, so the groups float.

<img src="images/lines/bubbles.svg" alt="The bubbles line at 110, 80 and 52 columns">

[`lines/bubbles.lua`](lines/bubbles.lua)

### 📐 Slanted

Diagonal transitions, with the working directory and the branch on the left and language server progress on the right.
Progress is adaptive: it truncates its message to the room it gets, then shrinks to its spinner.

<img src="images/lines/slanted.svg" alt="The slanted line at 110, 80 and 52 columns">

[`lines/slanted.lua`](lines/slanted.lua)

### 🪶 Minimal

No glyphs and no backgrounds: `transitions = { left = {}, right = {} }`, and segment styles that set only a foreground, so every segment is drawn on the fill.
The mode shows its colour as text, through an `hl` function of the mode's name.

<img src="images/lines/minimal.svg" alt="The minimal line at 110, 80 and 52 columns, and its inactive line">

[`lines/minimal.lua`](lines/minimal.lua)

### 🌐 Global

A dense line for `laststatus = 3`, where one statusline serves the whole editor: the working directory, branch and file, language server progress in the centre, and search matches, diagnostics, the pending command and the position on the right.
The pending command is a slot holding `%S`, which needs `showcmdloc = 'statusline'`.

<img src="images/lines/global.svg" alt="The global line at 110, 80 and 52 columns">

[`lines/global.lua`](lines/global.lua)

### 🪟 Special windows

Lines for file trees (neo-tree and nvim-tree), oil.nvim, quickfix and location lists, terminals and help.
Each one matches its windows with `when`, so they go before the lines of your main configuration:

```lua
local opts = recipe 'lines/powerline'
local special = recipe 'lines/special'
opts.segments = vim.tbl_extend('error', opts.segments, special.segments)
opts.lines = vim.list_extend(vim.list_extend({}, special.lines), opts.lines)
opts.override_local = true -- quickfix windows set their own 'statusline'
require('seamline').setup(opts)
```

<img src="images/lines/special.svg" alt="The lines of a file tree, oil, a quickfix list, a terminal and help">

The labels are chunks with a background of their own, so each segment shows two colours and still meets the fill in the colour of its last chunk.
The terminal segment polls `b:term_title` once a second with `every = function(term) return term and 1000 or nil end`, so the timer runs only while a terminal is drawn.

[`lines/special.lua`](lines/special.lua)

## 🧩 Segments

Each segment is drawn alone, at its natural width and in each of its variants.

### 🔤 Encoding

The encoding and line endings, shown only where they differ from UTF-8 and the platform's own line endings, so the segment costs no space for ordinary files.
Returning `nil` from the provider is all it takes to hide it.

<img src="images/segments/encoding.svg" alt="The encoding segment for latin1 with DOS line endings, and for UTF-8 with a byte order mark">

[`segments/encoding.lua`](segments/encoding.lua)

### 🏷️ Filetype

The filetype, with its icon and colour from [nvim-web-devicons](https://github.com/nvim-tree/nvim-web-devicons) when that plugin is installed; narrow windows show only the icon.
The icon is a chunk of its own with the devicon's colour as its foreground, over the segment's background.

<img src="images/segments/filetype.svg" alt="The filetype segment with an icon, narrowed to the icon, and without devicons">

[`segments/filetype.lua`](segments/filetype.lua)

### ↹ Indent

Spaces or tabs, and the width of a level, with a symbol in narrow windows.
It refreshes on `OptionSet` for `expandtab`, `shiftwidth` and `tabstop`.

<img src="images/segments/indent.svg" alt="The indent segment for four spaces and eight-column tabs, each also narrowed to a symbol">

[`segments/indent.lua`](segments/indent.lua)

### 🚩 Options

Flags for the window options that change how text is shown, `spell` with its languages, `wrap` and `list`, abbreviated to one letter each in narrow windows.
It is scoped to windows, since those options are window-local.

<img src="images/segments/options.svg" alt="The options segment with all three flags, narrowed to letters, and with wrap alone">

[`segments/options.lua`](segments/options.lua)

### 🧠 LSP clients

The language servers attached to the buffer, in three variants: their names, their count, and a single symbol.

<img src="images/segments/lsp_clients.svg" alt="The LSP clients segment naming two servers, counting them, and as a single symbol">

[`segments/lsp_clients.lua`](segments/lsp_clients.lua)

### 🌿 Git status

Staged, modified and untracked files, from `git status` run asynchronously.
Its `key` is the window's working directory, so every window in one directory shares a single run, and `throttle = 2000` keeps a burst of writes from starting a run each.
Narrow windows show the total.

<img src="images/segments/git_status.svg" alt="The git status segment with staged, modified and untracked counts, narrowed to the total, and with modified files only">

[`segments/git_status.lua`](segments/git_status.lua)

### ➕ Gitsigns

Lines added, changed and removed, as [gitsigns.nvim](https://github.com/lewis6991/gitsigns.nvim) counts them.
gitsigns announces changes with `User GitSignsUpdate` and the buffer in `data.buffer`, which the trigger's `target` returns, so only that buffer's entry is refreshed.

<img src="images/segments/gitsigns.svg" alt="The gitsigns segment with added, changed and removed counts, narrowed to the total, and with additions only">

[`segments/gitsigns.lua`](segments/gitsigns.lua)

### 📝 Words

The number of words in prose buffers, such as Markdown, text and LaTeX.
It is throttled rather than debounced, `throttle = 500`, so a buffer that becomes prose is counted at once while typing recounts at most twice a second.

<img src="images/segments/words.svg" alt="The words segment, and narrowed">

[`segments/words.lua`](segments/words.lua)

### 📜 Scrollbar

How far through the buffer the cursor is, as a block that fills from the first line to the last.

<img src="images/segments/scrollbar.svg" alt="The scrollbar segment at the top, a third, two thirds and the bottom of a buffer">

[`segments/scrollbar.lua`](segments/scrollbar.lua)

### 🕑 Clock

The time of day.
Its `every` is a function that returns the milliseconds until the next minute begins, so the clock turns over on the minute without ticking every second.

<img src="images/segments/clock.svg" alt="The clock segment">

[`segments/clock.lua`](segments/clock.lua)

### 🛰️ Remote

The host name when Neovim runs over SSH, so a remote session is never mistaken for a local one.
It is constant, `on = {}`, since the host does not change during a session.

<img src="images/segments/remote.svg" alt="The remote segment naming the host, and narrowed">

[`segments/remote.lua`](segments/remote.lua)

### 💤 Lazy updates

The number of plugin updates [lazy.nvim](https://github.com/folke/lazy.nvim)'s checker found, refreshed when lazy fires `User LazyCheck`.

<img src="images/segments/lazy_updates.svg" alt="The lazy updates segment, and narrowed">

[`segments/lazy_updates.lua`](segments/lazy_updates.lua)

### 🅽 Compact mode

The core mode segment with a second variant, the mode's first letter, for narrow windows.
It shows how to adapt a core segment: the factory's result is an ordinary specification, and `render` is overridden like any field.

<img src="images/segments/mode_compact.svg" alt="The mode segment for NORMAL and INSERT, each also narrowed to its first letter">

[`segments/mode_compact.lua`](segments/mode_compact.lua)

## 🧪 Writing a recipe

A new recipe is a file in `segments/` or `lines/` with a comment saying what it shows and why it is built as it is.
`tests/test_recipes.lua` loads every recipe, draws it, and checks its behaviour; `scripts/recipe_scenes.lua` gives its images the stub values they are drawn from; and this file shows its image and links it, which the tests check.
