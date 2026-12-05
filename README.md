# seamline.nvim

A statusline for Neovim whose transitions are coloured correctly by construction.

```
 NORMAL  ~/project/src/seamline  ~/project/src/seamline/main.txt [+]   E1 W2   1,1   50%
```

seamline draws the statusline from segments in a left-flush, a centred and a right-flush group.
Transitions between segments, such as powerline arrows, are resolved after layout from the segments that are actually drawn, so their colours are right however segments appear, disappear or shrink with the window width.

Around that it provides:

- Segments whose provider is cached per window, buffer, tab or a key of your choice, and refreshed by events and timers, with debouncing, throttling, async providers and retries.
- Segments that adapt to the space they get, through variants or a fit function, and a priority-driven choice of what to shrink and what to hide.
- Constant-width slots that redraw without laying the line out again, mouse clicks on segments or parts of them, and per-line overrides for inactive windows and special buffers.
- A small library of core segments: mode, working directory, file, git branch, diagnostics, LSP progress, search count, macro recording, showcmd, cursor position and percentage.

It requires Neovim 0.12 or later and `termguicolors`.

## Quick start

With [lazy.nvim](https://github.com/folke/lazy.nvim):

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

A segment of your own is a table with a `provider` and, usually, the events that change its value:

```lua
segments = {
    encoding = {
        on = { 'BufEnter', { 'OptionSet', pattern = 'fileencoding' } },
        provider = function(ctx) return vim.bo[ctx.buf].fileencoding end,
        render = function(enc) return ' ' .. enc .. ' ' end,
        hl = { bg = '#434c5e' },
        priority = 30,
    },
}
```

## Documentation

`:h seamline` documents the line and segment fields, content and styles, priorities, async providers, slots, clicks, the core segments and `seamline.invalidate()`.
`:checkhealth seamline` reports the configuration and the errors segments raised.

## Development

`make test` runs the suite, `make bench` measures the draw path against its budgets, and `make bench-compare BASE=<ref>` compares it with another revision.
`AGENTS.md` describes the conventions, and `docs/design.md` the design.

## License

Apache 2.0.
