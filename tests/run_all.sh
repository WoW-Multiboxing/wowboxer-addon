#!/usr/bin/env bash
# Runs every Lua test file with $LUA (default: lua, else texlua). Vectors are generated first if missing.
# JOBS=10 bash tests/run_all.sh runs that many files at the same time (every file is its own process and writes nothing
# shared); the default is one at a time. The output is the same, file by file. The two long matrix tests then run in
# parts (WBX_SHARD, tests/harness.lua H.mine); all parts together check exactly what the whole file checks.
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
  # the work list: "file" or "file@part/parts", longest first
  parts() { for k in $(seq 1 "$2"); do echo "$1@$k/$2"; done; }
  list() {
    parts tests/test_ui.lua 7; parts tests/test_sweep.lua 4
    ls -S tests/test_*.lua tests/test_*.py | grep -v -x -e tests/test_ui.lua -e tests/test_sweep.lua
  }
  # biggest files first: they take longest. A file without an .ok did not pass (also when it never started).
  list | xargs -P "$JOBS" -I{} bash -c \
    'f=${1%@*}; n=$(basename "$f"); if [ "$f" != "$1" ]; then export WBX_SHARD=${1#*@}; n=$n.${WBX_SHARD%/*}; fi; if run_one "$f" > "$OUT/$n.out" 2>&1; then : > "$OUT/$n.ok"; fi' _ {} || fail=1
  for t in $(list | sort); do
    n=$(basename "${t%@*}"); [ "${t%@*}" = "$t" ] || { n=${t#*@}; n=$(basename "${t%@*}").${n%/*}; }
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
