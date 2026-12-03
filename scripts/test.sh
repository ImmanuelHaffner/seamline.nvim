#!/bin/sh
# Runs each test file in a fresh headless Neovim with its own temporary HOME and XDG directories, kills files
# that exceed TIMEOUT seconds, and prints a summary of failed and hung files with the total wall time.
#
# Environment: FILES (space-separated test files; default every tests/**/test_*.lua), TIMEOUT (default 60),
# NVIM_BIN (the Neovim executable; default nvim). SEED and UPDATE_SCREENSHOTS pass through to the tests.

cd "$(dirname "$0")/.." || exit 2

if command -v timeout >/dev/null 2>&1; then
    timeout_cmd=timeout
elif command -v gtimeout >/dev/null 2>&1; then
    timeout_cmd=gtimeout
else
    echo 'scripts/test.sh: needs timeout (coreutils), installed as timeout or gtimeout' >&2
    exit 2
fi

# Resolve wrappers to the executable itself: a launcher such as snap's resets HOME, defeating the isolation below.
nvim_cmd=$("${NVIM_BIN:-nvim}" --clean --headless -i NONE -c 'lua io.write(vim.v.progpath)' -c 'qa!') || exit 2
timeout_s=${TIMEOUT:-60}
files=${FILES:-$(find tests -name 'test_*.lua' -not -path 'tests/fixtures/*' | sort)}

# Milliseconds where date supports %N, else whole seconds scaled.
now_ms() {
    n=$(date +%s%N)
    case $n in
        *N) echo $(($(date +%s) * 1000)) ;;
        *) echo $((n / 1000000)) ;;
    esac
}

start=$(now_ms)
failed=
hung=
count=0

for file in $files; do
    count=$((count + 1))
    tmp=$(mktemp -d "${TMPDIR:-/tmp}/seamline-test.XXXXXX") || exit 2
    mkdir -p "$tmp/home" "$tmp/config" "$tmp/data" "$tmp/state" "$tmp/cache"
    printf '\n== %s\n' "$file"
    # The parent editor exports NVIM, VIM, VIMRUNTIME and NVIM_LOG_FILE; they would connect to it, override the
    # runtime of the Neovim under test, or log into the user's state directory. Empty XDG_*_DIRS keep system
    # directories such as /usr/share/nvim/site off 'runtimepath'.
    env -u NVIM -u NVIM_LISTEN_ADDRESS -u NVIM_LOG_FILE -u NVIM_APPNAME -u VIM -u VIMRUNTIME -u VIMINIT \
        -u MYVIMRC \
        HOME="$tmp/home" \
        XDG_CONFIG_HOME="$tmp/config" XDG_DATA_HOME="$tmp/data" \
        XDG_STATE_HOME="$tmp/state" XDG_CACHE_HOME="$tmp/cache" \
        XDG_CONFIG_DIRS= XDG_DATA_DIRS= \
        SEAMLINE_TEST_TMP="$tmp" \
        "$timeout_cmd" -k 5 "$timeout_s" \
        "$nvim_cmd" --headless --clean -i NONE -u tests/init.lua -c "lua run_test_file('$file')" </dev/null
    status=$?
    rm -rf "$tmp"
    case $status in
        0) ;;
        124 | 137) hung="$hung $file" ;;
        *) failed="$failed $file" ;;
    esac
done

elapsed=$(($(now_ms) - start))
printf '\n'
for file in $failed; do printf 'FAILED %s\n' "$file"; done
for file in $hung; do printf 'HUNG   %s (exceeded %ss)\n' "$file" "$timeout_s"; done
printf '%d files in %d.%03ds\n' "$count" $((elapsed / 1000)) $((elapsed % 1000))

[ -z "$failed$hung" ]
