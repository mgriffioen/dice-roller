#!/usr/bin/env bash
# Builds `rblua`: Rockbox's own Lua core, compiled for this machine.
#
# The point is to run the tests with exactly the number semantics the iPod
# has -- `long` integers, truncating `/`, C-style `%`, no decimal literals --
# rather than desktop Lua's floats, which would pass code that cannot even
# load on the device. It is built 32-bit (-m32) because `long` is 32 bits on
# the iPod's ARM, so arithmetic that overflows there overflows here too.
#
# Fetches only apps/plugins/lua from Rockbox, at a pinned commit, and builds
# it against the small shims in this folder, which stand in for the parts of
# the plugin API the core touches. Needs git, gcc and 32-bit libc
# (gcc-multilib on Debian/Ubuntu).
#
# usage: build.sh OUT_DIR       -> OUT_DIR/rblua
set -euo pipefail

ROCKBOX_COMMIT=18d21274e44934a09e94bd650315dd3d36514cfc
HERE="$(cd "$(dirname "$0")" && pwd)"
OUT="$(mkdir -p "$1" && cd "$1" && pwd)"
SRC="$OUT/rockbox-src"

if [ ! -d "$SRC/.git" ]; then
    git clone --quiet --filter=blob:none --no-checkout https://github.com/Rockbox/rockbox.git "$SRC"
fi
git -C "$SRC" sparse-checkout set --no-cone /apps/plugins/lua/ > /dev/null
git -C "$SRC" checkout --quiet "$ROCKBOX_COMMIT"

BUILD="$OUT/build"
rm -rf "$BUILD"
mkdir -p "$BUILD"
cp "$SRC"/apps/plugins/lua/*.[ch] "$BUILD"/
# The rb.* bindings, the plugin entry point and Rockbox's allocator are the
# device side; the shims replace the headers that would pull them in.
( cd "$BUILD" && rm -f rocklib.c rocklib_img.c rocklib_events.c rocklua.c rockaux.c \
    tlsf_helper.c strftime.c luadir.c lua_user.c strpbrk.c \
    rockconf.h rocklib.h rocklibc.h rocklib_events.h rocklib_img.h )
cp "$HERE"/*.c "$HERE"/*.h "$BUILD"/

gcc -m32 -O1 -w -I"$BUILD" -o "$OUT/rblua" "$BUILD"/*.c
echo "$OUT/rblua"
