# mini.test v0.18.0
MINI_TEST_REV := 35c67cb7f2dc

NVIM_BIN ?= nvim
STYLUA ?= stylua
LUALS ?= lua-language-server
LUA_DIRS := $(wildcard lua tests scripts bench recipes)

# Empty when unset; scripts/test.sh applies the defaults.
export FILES TIMEOUT SEED UPDATE_SCREENSHOTS NVIM_BIN BASE

.PHONY: deps test check-design-coverage bench bench-compare screenshots format format-check typecheck

deps:
	@if [ "$$(git -C deps/mini.test rev-parse HEAD 2>/dev/null | cut -c1-12)" != "$(MINI_TEST_REV)" ]; then \
		rm -rf deps/mini.test && \
		git clone --quiet --filter=blob:none https://github.com/nvim-mini/mini.test deps/mini.test && \
		git -C deps/mini.test checkout --quiet $(MINI_TEST_REV); \
	fi

test: deps
	@sh scripts/test.sh

check-design-coverage: deps
	@$(NVIM_BIN) --clean -l scripts/check_design_coverage.lua

# Measures the design's budgets; fails when a median exceeds its budget.
bench:
	@$(NVIM_BIN) --headless --clean -l bench/run.lua

# Compares with BASE, e.g. `make bench-compare BASE=main`, printing a table for the pull request.
bench-compare:
	@sh scripts/bench_compare.sh

# Draws the images of the README and of the recipes into docs/images/ and recipes/images/.
screenshots:
	@$(NVIM_BIN) --headless --clean -l scripts/screenshots.lua

format:
	$(STYLUA) $(LUA_DIRS)

format-check:
	$(STYLUA) --check $(LUA_DIRS)

# LuaLS reads Neovim's API types from $VIMRUNTIME, so point it at the runtime of the Neovim in use.
typecheck:
	VIMRUNTIME="$$($(NVIM_BIN) --clean --headless -c 'lua io.write(vim.env.VIMRUNTIME)' -c q)" \
		$(LUALS) --check lua --checklevel=Warning --configpath="$(CURDIR)/.luarc.json"
