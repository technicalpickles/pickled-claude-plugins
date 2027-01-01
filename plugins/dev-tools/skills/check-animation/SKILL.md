---
name: check-animation
description: Use after changing anything that moves in a web page (canvas, SVG, CSS transitions, sprites, scroll or timed sequences), before saying an animation works, or when the user reports a motion glitch such as something jumping, overlapping, left behind, clipping, walking through a wall, or a pause button that does nothing. Films the page in a headless browser into one labeled grid of frames, with real clicks. Skip for static layout checks.
---

# Check animation

One screenshot can't show a motion bug. Each frame can look right while something jumps between two of them, or stays on screen long after its job is done. Film it and look at the frames together.

## Film it

[scripts/film.mjs](scripts/film.mjs) needs Node 22+ and a Chrome or Chromium. It installs nothing.

```bash
# play it for real: press start, then a frame every 500 ms for 12 s
node <skill-dir>/scripts/film.mjs page.html --click '#start' --every 500 --for 12000 --out play.png

# the same at phone size, pressing "Next" whenever it shows up
node <skill-dir>/scripts/film.mjs page.html --size 390x844 --click '#start' --click-when '#next' --out phone.png

# exact moments, when the page can freeze itself from its URL
node <skill-dir>/scripts/film.mjs 'page.html?t=6.4' 'page.html?t=6.6' 'page.html?t=6.8' --out handoff.png
```

It prints script errors, any control it couldn't click because something covered it, and sideways overflow, and exits 1 if it found any. Then **open the grid and look at it.** A clean exit says nothing about how it looks.

`--help` lists every option.

## Steps

1. **Film the whole thing first**, at computer size and phone size. Use the real controls, since a check that sets the page's state directly misses a dead button.
2. **Zoom in on the handoffs.** Starts, stops, pick-ups, drop-offs, a character changing pose, one scene ending. Take stills 100 to 200 ms apart around each.
3. **Test the controls mid-move:** pause, skip, back, replay. Pause passes only if frames taken after it are identical.
4. **Fix, then film the same moments again**, plus a full play-through. A fix to one path often moves something else.

If the page has no way to freeze, add one: read a time from the URL, draw that moment, stop. It's a few lines when drawing is a function of time, and it makes every later check quick. For anything over about ten seconds, it pays for itself the first time.

## What to look for

| Look for | Usually shows up |
|---|---|
| **Left behind:** still on screen after its job is done | Later in a full play-through, never in a still of its own scene |
| **Jump:** a big position change between neighboring frames | Where two moves meet, or at a loop point |
| **Wrong layer:** in front of what it should be behind | Doors, desks, bridges |
| **Path trouble:** through a wall, off the road, across a label | Phone layout, where paths get squeezed |
| **Detached:** a carried item, shadow or bubble drifting from its owner | Turns, and the first and last frame of a move |
| **Pop:** appears or vanishes with no transition | Scene changes |
| **Covered:** a caption or button over the action | Phone size, longest text |

When something looks wrong, name the frame and its time before you change code. "Left behind" is often deliberate leftover code from an earlier fix, so find out why it's there before you delete it.

## Report

Say what you filmed (sizes, how long, which controls) and what you saw. Say it was a headless browser. That doesn't cover a real phone's speed, touch or fonts, so don't claim it does.
