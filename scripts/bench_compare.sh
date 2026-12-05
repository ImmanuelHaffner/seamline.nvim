#!/bin/sh
# Compares the benchmarks of the working tree with those of BASE, on this machine, and prints one Markdown table.
# BASE is checked out into a temporary worktree; both are measured by this tree's bench/run.lua, so the harness and
# the line are the same and only seamline's own code differs.
set -eu

: "${BASE:?set BASE to the ref to compare against}"
# The binary itself: a launcher such as snap's may not pass a redirected stdout through.
NVIM_BIN=$("${NVIM_BIN:-nvim}" --clean --headless -i NONE -c 'lua io.write(vim.v.progpath)' -c 'qa!')
root=$(git rev-parse --show-toplevel)
dir=$(mktemp -d)
trap 'git -C "$root" worktree remove --force "$dir/base" >/dev/null 2>&1 || true; rm -rf "$dir"' EXIT

git -C "$root" worktree add --quiet --detach "$dir/base" "$BASE"
base_sha=$(git -C "$dir/base" rev-parse --short HEAD)
head_sha=$(git -C "$root" rev-parse --short HEAD)

cd "$root"
# A median above its budget makes run.lua exit non-zero; the comparison still prints.
BENCH_FORMAT=tsv "$NVIM_BIN" --headless --clean -l bench/run.lua "$dir/base" >"$dir/base.tsv" || true
BENCH_FORMAT=tsv "$NVIM_BIN" --headless --clean -l bench/run.lua "$root" >"$dir/change.tsv" || true

if [ -n "$(git -C "$root" status --porcelain -- lua)" ]; then
    head_sha="$head_sha+"
fi
printf '| Scenario | %s median (µs) | %s median (µs) | Change |\n' "$base_sha" "$head_sha"
printf '|---|---:|---:|---:|\n'
awk -F '\t' '
    NR == FNR { base[$1] = $2; next }
    {
        b = base[$1]
        if (b == "") { printf "| %s | — | %.2f | — |\n", $1, $2; next }
        printf "| %s | %.2f | %.2f | %+.1f%% |\n", $1, b, $2, ($2 - b) / b * 100
    }
' "$dir/base.tsv" "$dir/change.tsv"
