# Dice Roller for Rockbox (iPod mini 2G)

A port of the Playdate dice roller to [Rockbox](https://www.rockbox.org/)'s
Lua plugin system, aimed at the **2nd generation iPod mini** (138×110, four
shades of grey, click wheel). It should also run on other Rockbox targets
that build Lua, since the screen size and palette are read at start-up, but
the mini 2G is the only one that has been tested, and only in Rockbox's
simulator.

Same game as the Playdate version: choose the die, how many, a modifier and
advantage/disadvantage, then spin the wheel to throw. Past rolls are kept
too. The crank becomes the click wheel.

## Installing

1. Install Rockbox on the iPod (Rockbox Utility does it: pick
   "Apple iPod mini 2G").
2. Build the single-file plugin:

   ```bash
   python3 rockbox/bundle.py
   ```

   This writes `rockbox/build/dice_roller.lua` (about 90 KB).
3. With the iPod mounted as a disk, copy that file to
   `/.rockbox/rocks/games/` on the iPod.
4. Eject. On the iPod go to **Plugins → Games → dice_roller**.

Settings and history are saved next to it in `/.rockbox/rocks/games/`, as
`dice_roller.cfg` and `dice_roller.log`. Both are plain text.

## Controls

| Where        | Control           | Does                                             |
|--------------|-------------------|--------------------------------------------------|
| Setup        | Wheel             | Move between rows (die, how many, modifier, and advantage for d20) |
|              | `<<` / `>>`       | Change the selected value                        |
|              | SELECT            | Go to the throw                                  |
|              | PLAY              | Past rolls                                       |
|              | MENU              | Options: sound, roll style, clear history, quit  |
| Throw        | Wheel             | Spin to shake the dice; stop to let them land (holding SELECT also winds) |
|              | SELECT            | Throw again (once the result is showing)         |
|              | MENU              | Back to setup                                    |
| Past rolls   | Wheel             | Browse                                           |
|              | SELECT            | Throw that roll again                            |
|              | MENU              | Back                                             |

Connecting USB quits the plugin cleanly.

## Layout

```
rockbox/
  bundle.py              joins src/ into one file for the iPod
  src/dice_roller.lua    entry point and main loop (20 fps)
  src/dr/
    fixed.lua            integer maths: 1/64 px positions, sine table, isqrt
    gfx.lua              greyscale palette, polygons, ellipses, text helpers
    numerals.lua         stroke-drawn digits for the big total
    dice.lua             dice types, shapes, physics, drawing, scoring
    layout.lua           fits N dice into the tray
    input.lua            click-wheel and button events
    sfx.lua              beeps
    storage.lua          small text save files
    settings.lua, history.lua
    game.lua             scene switching
    scenes/              setup, roll, history
  tests/                 specs + a fake `rb` that checks every draw call
  tools/hostlua/         builds Rockbox's Lua for the host, for the tests
```

`src/dr` mirrors `source/lib` in the Playdate version, but it is a rewrite
rather than shared code: the two platforms' Lua is not the same language
(see below).

## Things worth knowing

- **Rockbox Lua is integer-only.** Numbers are 32-bit `long`. `/` truncates,
  `%` is C's remainder (`-1 % 8 == -1`), and a literal like `0.5` is a syntax
  error. There is no `math.sin`, `math.sqrt` or `print`. So everything is
  fixed point: positions in 1/64 pixel, trig in 1/1024 from a table, angles in
  whole degrees. Use `F.wrap`, not `%`, for anything that can go negative.
- **Memory is tight.** Plugins get a 512 KB buffer. The app uses about 260 KB
  live in the simulator. If Lua runs out, Rockbox takes the audio buffer,
  which stops music playing. The hot paths reuse scratch tables so a throw
  makes little garbage.
- **No file stays open across an allocation.** In the simulator, a garbage
  collection that runs while a file is open hangs the plugin. `storage.lua`
  reads or writes the whole file in one call and parses or builds strings
  with the file closed.
- **The wheel only reports when the button queue is empty**, so the main loop
  drains the queue all frame long (`Input.collect`) instead of reading one
  event per frame.
- Physics constants are the Playdate ones rescaled from 30 fps/400 px to
  20 fps/138 px.

## Tests

```bash
rockbox/tests/run.sh
```

The tests run under `rblua`: Rockbox's own Lua core, built 32-bit for the
host by `tools/hostlua/build.sh` at a pinned Rockbox commit. So any code that
would fail to load, or compute differently, on the iPod fails here too. The
first run clones part of Rockbox and builds it. It needs git, python3 and a
gcc that can build 32-bit (`gcc-multilib` on Debian/Ubuntu). That rules out
macOS, so run them on Linux (or in CI).

Every scene is drawn against a fake `rb` that rejects non-integer arguments
and any text that would fall off the 138×110 screen. The app suite loads the
bundled file and plays it end to end: roll, menus, history, saving, quit.

For a closer look, build the Rockbox UI simulator for the `ipodmini2g`
target (`tools/configure`, choose the simulator) and copy the bundle into
its `simdisk/.rockbox/rocks/games/`.
