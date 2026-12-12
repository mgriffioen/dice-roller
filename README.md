# Dice Roller

> There is also a port for Rockbox on the iPod mini 2G: see [rockbox/README.md](rockbox/README.md).

A D&D/RPG dice roller for the [Playdate](https://play.date/). Set up the throw --
die type, how many, a `+N` modifier, and advantage or disadvantage on a d20 --
then turn the crank. The dice scatter across the tray, bouncing off the walls and
off each other until the throw runs out of steam, then land one by one and the
total slides up on an overlay. Past rolls are kept on a second page, and any of them can be
thrown again.

Written in Lua against the Playdate SDK, with comments aimed at someone learning
the platform.

## Building and running

You need the [Playdate SDK](https://play.date/dev/) installed (`pdc` on your
PATH).

```sh
pdc source DiceRoller.pdx     # compile
open DiceRoller.pdx           # macOS: opens in the Playdate Simulator
```

On Linux/Windows, launch the Simulator and open `DiceRoller.pdx` from it. To put
it on hardware, use the Simulator's **Device → Upload Game to Device**, or zip
the built `DiceRoller.pdx` and upload it at
<https://play.date/account/sideload/>. Builds are gitignored — a `.pdx` is
output, not source, so it isn't kept in the repo.

The Simulator has a crank dial in the control panel below the device: drag it
round with the mouse to crank. The **Docked** checkbox beside it folds the crank
away, which is how to exercise the A-button fallback.

## Controls

**Setup screen** — a list of fields: die type, how many, modifier, and (on a
d20) advantage/disadvantage.

| Input | Action |
| --- | --- |
| Up / Down | Choose a field |
| Left / Right | Change the selected field |
| Crank | Change the selected field, faster — `+20` is forty button presses or about half a turn |
| A | Go to the rolling screen |
| B | Open the history page |

Die type and count wrap around; the modifier clamps at ±20. The
advantage/disadvantage row only appears for a d20, and resets to normal if you
switch to another die.

**Rolling screen**

| Input | Action |
| --- | --- |
| Crank | Wind up and throw. Keep going until the meter fills, then stop and let the dice land. |
| A (crank docked) | Fallback throw, for a docked crank or a quick test |
| A (on the result) | Roll again with the same dice |
| B | Back to the setup screen |

**History page** — B from the setup screen. The last 20 rolls, newest first.

| Input | Action |
| --- | --- |
| Up / Down, or crank | Browse |
| A | Throw the selected roll again |
| B | Back to the setup screen |

## The system menu

Press the menu button for the three settings, which is as many as the Playdate
system menu takes:

| Item | Values | |
| --- | --- | --- |
| `sound` | on / off | Resets to on each launch |
| `roll` | `scatter` / `in place` | How the dice move — see below. Remembered between launches |
| `clear history` | | Throws away the last 20 rolls |

## Modifiers, advantage and disadvantage

The modifier is applied once to the whole throw, not per die: `3d6+2` rolls three
d6 and adds 2 to the sum, so it spans 5–20. The setup screen shows the notation
and the range it can produce.

Advantage rolls two d20 and keeps the higher; disadvantage keeps the lower. Both
dice are thrown and animated, and the one that didn't count is crossed out where
it lies, so you can see what was discarded. With a count above one it applies per
roll — `3d20 adv` throws three pairs and keeps the best of each.

Two details worth getting right, both covered by the tests:

- **A natural 20 is about the die, not the total.** Rolling 13 with a `+7` is a
  20, but it isn't a critical hit, and the banner doesn't appear. Rolling a 20
  with a `-2` still is one.
- **Under advantage, the banner follows the kept die** — a 20 alongside a 3 is a
  natural 20; under disadvantage that same pair isn't.

Advantage changes which results are *likely*, not which are *possible*, so it
doesn't move the ends of the range.

## Roll history

Every roll is kept — its notation, total, and the individual dice — and the last
20 survive a restart. Picking one and pressing A throws it again: each entry
stores enough to rebuild the throw (die type, count, modifier, mode), so
`2d20+3 dis` comes back exactly as it was.

That file outlives the code that wrote it, which is worth designing for rather
than hoping about. Entries carry a version so a future format change is
discarded instead of half-read into a crash, and anything rebuilt from disk is
re-validated on the way out: a count above the die's current limit is clamped, a
modifier beyond ±20 is clamped, advantage on a die that no longer allows it is
dropped, and an entry naming a die type that no longer exists simply refuses to
load rather than crashing.

## How d100 works

A d100 isn't one die — it's a pair of d10s: a *tens* die reading `00`–`90` and a
*units* die reading `0`–`9`, added together. `00 + 0` reads as 100, not 0. The
app rolls and animates both dice, shows them side by side, and displays each
result as `70+3=73`.

## How a throw moves

There are two styles, on the `roll` item in the system menu. The choice is kept
in `settings` next to the history, so it survives a relaunch.

**`in place`** is the original animation: every die holds the position the
layout gave it and spins on the spot, hopping up and down on a sine wave. Spin
and hop are both read straight off the shared crank energy, so the whole handful
moves as one. It is the cheaper of the two — no collision pass and no square
roots per die per frame — and the easier to read, because every die stays
exactly where you last looked for it.

**`scatter`** is the default, and the rest of this section.

Cranking does not spin the dice on the spot: it throws them. Each die carries a
velocity across the tray and a height above it, and every frame it falls under
gravity, bounces when it hits the table, loses speed to friction, and reflects
off the walls of the play area. Dice that run into each other are pushed apart
and swap the head-on part of their velocity, which is an elastic bounce between
two equal masses. Between them, those two rules are what make a handful of dice
look like a handful of dice rather than a dozen identical animations.

Three details are worth calling out, because each one fixes something that
looked wrong before it was there:

- **A shove steers as well as pushes.** The crank feeds the dice a kick every
  frame it is turning, aimed near — but never exactly at — the way the die is
  already going. It has to turn the whole velocity rather than just add speed
  along the heading: a kick that only pushed forwards gets clamped back to the
  same vector every frame, and the die ends up running on rails, bouncing
  between two walls in a straight line. Turning the heading is what makes the
  path wander.
- **A die seats itself on the nearest matching angle.** A regular polygon looks
  identical rotated by `360 / sides`, so a landing die turns to the nearest one
  instead of unwinding all the way back to zero. It comes to rest at a
  believable angle, and gets there in a few frames rather than a spin-down.
- **Then it gathers.** A die that stopped wherever the physics left it would be
  honest and unreadable — twelve of them would be a pile — so a landed die
  takes one short eased slide back into the slot the layout picked for it.
  The slide is timed by distance, so a die that stopped next to its slot nudges
  into it while one that stopped across the tray takes longer, rather than every
  die zipping home at whatever speed its own distance worked out to.

The constants at the top of the physics section in `source/lib/dice.lua` —
gravity, the two restitutions, the drags, the speed and spin caps, how far a
shove or a wall may swing the heading — are all tuned by eye. The point is that
it *reads* as a real throw, not that it is a correct simulation.

The clatter follows from this rather than from a timer: `Dice.collide` returns
how many impacts happened that frame, walls included, and the roll scene plays a
blip when there were any (at most one every few frames). What you hear is what
you can see happening. `in place` feeds the same counter — a die reports an
impact each time its sine crosses zero, which is the moment it touches down —
so one rule covers the clatter in both styles.

The two styles meet again at the landing: whichever way a die was moving, it
seats itself on the nearest same-looking angle and eases down onto the table
over a few frames. In `in place` that replaces the original's instant snap
upright. The resting pose is identical either way — a regular polygon turned by
a multiple of `360 / sides` draws exactly as it would at zero — so what changed
is the few frames getting there, not where it ends up.

## Two drawing flags

`source/lib/dice.lua` opens with a pair of constants, both on by default:

- **`SHOW_FACETS`** — interior facet lines: an inset face with spokes out to the
  corners, a rim on the d2 coin, and for the d20 its real face-on projection, a
  central triangle with three spokes. A die reads as a die because of its
  facets; the silhouette on its own is just a polygon.
- **`SHOW_SHADOW`** — a dithered ellipse on the ground beneath each die. It
  stays put while the die hops above it and shrinks as the die rises, which is
  what makes the hop read as height rather than as the die sliding up the
  screen.

Set either to `false` for the flat look back. They are worth trying on hardware
rather than in the Simulator: the facets are thin lines close together, and
that is exactly the kind of detail the real display renders differently.

One thing to expect — at the sizes a crowded roll uses, the number covers most
of the die's middle, so the facets read mainly at the edges, on single-digit
faces, and while the dice are tumbling. It is texture at the margins, not a
transformation.

## Project layout

```
source/
  main.lua            entry point: seeds RNG, sets refresh rate, owns the scene switch
  pdxinfo             game metadata (name, bundle ID, version) that pdc bakes in
  lib/
    dice.lua          dice types, shapes, scoring a throw, and the Die class
    layout.lua        fits N dice into a rectangle at the largest size that works,
                      which doubles as the tray they career around inside
    util.lua          drawing helpers: panels, bars, screen dimming
    numerals.lua      digits drawn as stroke paths, so they fit at any size
    sfx.lua           synth blips -- no audio files needed
    settings.lua      preferences that outlive a launch, saved the same way
    history.lua       the last 20 rolls, saved with playdate.datastore
  scenes/
    setup.lua         the field list: die type, count, modifier, advantage
    roll.lua          the crank throw, the settle sequence, the result overlay
    history.lua       the second page: browse past rolls, throw one again
  launcher/
    card.png          350x155 launcher tile
    icon.png          32x32 icon
tests/                pure-logic tests that run without the Simulator
```

## Things worth knowing (the notes I'd have wanted on day one)

**`playdate.update()` is the whole loop.** Define it as a global and the SDK
calls it once per frame. `playdate.display.setRefreshRate(30)` sets that rate;
30 is the default and plenty for this.

**This app draws everything every frame** rather than using
`playdate.graphics.sprite`. `gfx.clear()` at the top of the frame, then draw.
Sprites earn their keep when you have many objects with dirty-rect tracking and
z-ordering; a dozen polygons don't need it, and immediate-mode drawing is far
easier to read.

**The crank is polled, not evented.** `playdate.getCrankChange()` returns the
degrees moved since the last call (signed, plus an accelerated variant). There's
also a `playdate.cranked(change, accel)` callback if you prefer. Note that
`playdate.isCrankDocked()` is true when the crank is folded away — always give
players a button fallback, which is what holding A does here.

**The screen is 400×240 and 1-bit.** No greys. "Grey" is a dither pattern:
`gfx.setPattern({0xAA, 0x55, ...})` gives the checkerboard used to knock back
the dice behind the result overlay. Design in black-on-white shapes with fat
outlines and it reads well.

**There is no vector text**, and scaling the system font only works in whole
multiples — 16px or 32px, nothing between — because a fractional scale doubles
some pixel rows and not others. That is fine when any of those sizes will do.

It was not fine for numbers that have to fit inside a die whose size the layout
picks freely: a d20 at 63px and one at 78px got the same 32px number, and a
two-digit face had to drop a whole step to fit. So the dice faces and the result
total use `lib/numerals.lua` instead — digits defined as stroke paths on a unit
grid and drawn as shapes. Any height, crisp at all of them, and chamfered to sit
with the faceted dice.

Drawing a dozen numbers stroke by stroke every frame would be hundreds of Lua
calls, so each one is rendered into an offscreen `gfx.image` once and blitted
after. That caching trick is worth knowing on its own: `gfx.pushContext(img)`,
draw, `gfx.popContext()`, then `img:draw()` forever after. The roll scene
pre-renders every face a throw can show before the first frame, so the tumble
never stutters the first time a value comes up.

**One config table beats threading arguments.** A throw is described by
`{ spec, count, modifier, mode }`, built on the setup screen and handed to the
roll scene. Everything in `Dice` takes that one table, so adding the modifier and
advantage meant changing what goes *in* it rather than changing signatures
everywhere. Advantage also fell out almost free: a d100 was already a *group* of
two dice scored together, and an advantage pair is the same shape with a
different scoring rule.

**Shapes come from `playdate.geometry.polygon`.** Each die shape is stored as
unit-circle points, then rotated, scaled and translated at draw time
(`Die:drawPolygonDie`). One table works at any size and any angle — and the
facet lines are stored the same way and pushed through the same transform, so
the interior detail tumbles and squashes with the body instead of sliding
around on it.

Draw order matters more than it looks: facets first and thin, then the
silhouette over them and thick. The outline staying the strongest edge is what
holds the shape together when a crowded roll shrinks the dice.

**`import` is not `require`.** It's resolved by `pdc` at compile time and can't
return a value, so modules export globals (`Dice`, `Layout`, `Util`, `Sfx`,
`History`). The
`class()` function from `CoreLibs/object` also defines a global — `class("Die")`
creates `Die`.

**Saving is one call.** `playdate.datastore.write(table, filename)` serialises a
plain Lua table into the game's save folder and `read` gives it back — no format
to define, as long as everything in it is a string, number, boolean, or another
such table. Two things that aren't obvious: put a version number in the file so
a later format change can be recognised and discarded, and re-validate whatever
comes back, because a save file outlives the code that wrote it.

**Seed the RNG yourself.** `math.randomseed(playdate.getSecondsSinceEpoch())`,
or every launch replays the same "random" rolls.

**Sound is free.** `playdate.sound.synth.new(playdate.sound.kWaveSquare)` and
`synth:playNote(freq, volume, length)` gets you a full sound set without
shipping a single audio file. Use a small pool of voices so overlapping blips
don't cut each other off.

## Tests

```sh
tests/run.sh          # needs lua5.4 and python3
```

The game rules are plain Lua, so they can be verified without the Simulator. The
script rewrites the SDK's compound assignment operators (`+=`, `*=`) into stock
Lua 5.4, stubs the handful of `playdate.*` calls the logic touches, and checks:

- every die type produces every one of its faces, and nothing out of range
- percentile scoring, including the `00 + 0 = 100` case
- advantage keeps the higher die and disadvantage the lower, exactly one die per
  pair is crossed out, and over many rolls disadvantage < normal < advantage
- totals stay inside the advertised range across every combination of die type,
  count, modifier and mode
- natural 20 / natural 1 is judged on the die rather than the modified total
- the setup screen's field list: wrapping, clamping the modifier at ±20, the
  count clamping when you switch to a die with a lower limit, and the cursor
  never pointing at the d20-only row after leaving the d20
- the numerals: widths scale with height and digit count, a number too wide for
  its box shrinks until it fits, every digit 0-9 actually has a glyph (a missing
  one would draw nothing, silently, for one digit), and repeats come from the
  cache instead of re-rendering
- a die's number never exceeds its share of the die at any size, a bigger die
  always gets a bigger number, and the setup preview does not jump size as you
  scroll the die list
- the layout solver keeps every die on screen at every supported count
- the throw is really a throw: every die travels a good fraction of the tray, no
  two dice move in lockstep, no die ever leaves the tray or sinks below the
  table, and every one of them is back in its reading position, flat and still,
  by the time the overlay is up
- dice that overlap are pushed apart, dice meeting head-on bounce apart, dice
  already moving apart are not bounced a second time, and a landed die does not
  shove the ones still in the air
- the `in place` style really does hold every die on its slot while still
  hopping, spinning, clattering and reaching a valid total, and switching styles
  between throws takes effect on the next one
- settings survive a reload, are not disturbed by writes to the history, fall
  back to the defaults when the file is corrupt or from a future version, and
  every style the menu offers is one the game will accept
- every die type draws without error at every size, mid-tumble at a range of
  angles, landing, at rest, and crossed out — which is what catches a shape
  added without the matching facet geometry
- a full throw — crank, release, settle, result — reaches a valid total, in a
  reasonable number of frames, via both the crank and the button fallback
- the history: ordering, the 20-entry cap, surviving a reload, rebuilding a
  throw from an entry, clamping stale values, discarding a corrupt or
  future-versioned file, and browsing/wrapping/scrolling the page — including
  that an empty history is navigable rather than a crash

Drawing is stubbed, so this checks behaviour, not pixels — for those, run it.

## Ideas for next

- Saved roll presets, pinned to the top of the history page
- Accelerometer shake as an alternative to the crank
  (`playdate.readAccelerometer()`, after `playdate.startAccelerometer()`)
