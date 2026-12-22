#!/usr/bin/env bash
# Runs every Lua test file with $LUA (default: lua, else texlua). Vectors are generated first if missing.
# JOBS=10 bash tests/run_all.sh runs that many files at the same time (every file is its own process and writes nothing
# shared); the default is one at a time. The output is the same, file by file.
set -euo pipefail
cd "$(dirname "$0")/.."
# Windows without a lua binary: real Lua 5.1 through lupa (python -m pip install --user lupa)
LUA="${LUA:-$(command -v lua || command -v luajit || command -v texlua || echo "python tools/lua.py")}"
[ -f tests/vectors/custom.json ] || node tools/export_vectors.js
run_one() {
  case "$1" in
    *.py) echo "== $1 (python)"; python "$1" ;; # Python tests (tools: read_log's talent-tree comparison)
    *) echo "== $1 ($LUA)"; $LUA "$1" ;;
  esac
}
JOBS="${JOBS:-1}"
fail=0
if [ "$JOBS" -gt 1 ]; then
  OUT=$(mktemp -d)
  export LUA OUT
  export -f run_one
  # biggest files first: they take longest. A file without an .ok did not pass (also when it never started).
  ls -S tests/test_*.lua tests/test_*.py | xargs -P "$JOBS" -I{} bash -c \
    'n=$(basename "$1"); if run_one "$1" > "$OUT/$n.out" 2>&1; then : > "$OUT/$n.ok"; fi' _ {} || fail=1
  for t in tests/test_*.lua tests/test_*.py; do
    n=$(basename "$t")
    cat "$OUT/$n.out" || true
    [ -f "$OUT/$n.ok" ] || { echo "FAIL: $t"; fail=1; }
  done
else
  for t in tests/test_*.lua tests/test_*.py; do
    [ -f "$t" ] || continue
    run_one "$t" || fail=1
  done
fi
exit $fail
