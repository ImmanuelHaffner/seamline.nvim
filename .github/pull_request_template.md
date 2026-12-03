## What and why

<!-- What this changes, and the problem it solves. Link the issue it closes, if any. -->

## Design

<!-- Which sections of docs/design.md this implements or changes. A behaviour change updates the design in this same pull request; if the design is untouched, say why none was needed. -->

## Tests

<!-- Which documented behaviours the new or changed tests cover, and the design sections they declare in `covers`. Point out any behaviour you could not test, and why. -->

## Benchmarks

<!-- Required when the change touches code that runs during statusline evaluation (see AGENTS.md): paste the table from `make bench-compare BASE=<base>`. Justify any scenario more than 10% slower. Otherwise write "Not performance-sensitive." -->

## Checklist

- [ ] The title follows Conventional Commits (`<type>(<scope>): <subject>`), and a breaking change is marked with `!`.
- [ ] `make test` and `make check-design-coverage` pass locally.
- [ ] StyLua and LuaLS report nothing new.
- [ ] `docs/design.md` and `docs/testing.md` describe the behaviour as merged.
- [ ] User-facing changes are documented in the help file.
