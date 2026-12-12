#!/usr/bin/env bash
# Runs the Rockbox port's tests under rblua: Rockbox's own integer-only Lua,
# built for this machine (tools/hostlua/build.sh), so nothing here can pass
# that would fail to load or compute differently on the iPod.
#
# Requires: git, gcc with 32-bit support (gcc-multilib) and python3. The
# interpreter is built once into rockbox/.hostlua and reused.
set -euo pipefail

cd "$(dirname "$0")/.."
ROOT="$PWD"
RBLUA="$ROOT/.hostlua/rblua"
if [ ! -x "$RBLUA" ]; then
    tools/hostlua/build.sh "$ROOT/.hostlua" > /dev/null
fi

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

# The bundle is what goes on the iPod, so it is built and tested too.
python3 bundle.py "$TMP/dice_roller.lua" > /dev/null

# Each suite must say it passed: a spec that dies quietly -- os.exit from
# inside the app, say -- would otherwise look exactly like a green run.
for spec in tests/*_spec.lua; do
    out=$("$RBLUA" "$spec" "$ROOT/src" "$ROOT/tests" "$TMP" 2>&1) || { echo "$out"; exit 1; }
    echo "$out"
    case "$out" in
        *"checks passed"*) ;;
        *) echo "$spec ended without reporting a result"; exit 1 ;;
    esac
done
