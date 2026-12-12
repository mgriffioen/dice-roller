#!/usr/bin/env python3
"""Bundle the Rockbox port into the single file that goes on the iPod.

The source is split into modules (src/dr/...) for the same reason any program
is, but a single file is far easier to install: one copy into
/.rockbox/rocks/games/ and it appears under Plugins > Games. So each module is
wrapped as a package.preload entry -- which `require` checks before it looks
on disk -- and the entry point goes last.

Line numbers in an error on the iPod refer to this bundled file; each module
starts with a `-- module: dr.name` marker to make finding the source easy.

usage: bundle.py [OUT]     (default: build/dice_roller.lua next to this file)
"""
import pathlib
import sys

HERE = pathlib.Path(__file__).resolve().parent
SRC = HERE / "src"
ENTRY = SRC / "dice_roller.lua"


def module_name(path):
    rel = path.relative_to(SRC).with_suffix("")
    return ".".join(rel.parts)


def bundle():
    parts = [
        "-- Dice Roller for Rockbox -- bundled from rockbox/src by rockbox/bundle.py.\n"
        "-- Edit the source there, not this file.\n"
    ]
    for path in sorted((SRC / "dr").rglob("*.lua")):
        name = module_name(path)
        body = path.read_text()
        parts.append(
            f"\n-- module: {name}\n"
            f'package.preload["{name}"] = function(...)\n{body}\nend\n'
        )
    parts.append("\n-- entry point\n" + ENTRY.read_text())
    return "".join(parts)


def main():
    out = pathlib.Path(sys.argv[1]) if len(sys.argv) > 1 else HERE / "build" / "dice_roller.lua"
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(bundle())
    print(out)


if __name__ == "__main__":
    main()
