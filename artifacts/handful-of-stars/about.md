---
title: "A Handful of Stars"
summary: "Pack a firework shell by hand, light it over a snowy lake, and see it open the way you laid it. Hearts, names and a New Year countdown included."
shelf: simulations
tags: [fireworks, new-year, webgl, web-audio, physics, night]
made: 2026-12-28
status: published
stage: tall
featured: true
autorun: true
capture_wait: 15000
---

A firework shell lies open on a bench, and beyond it is a lake at night with hills around it. The pellets that burn in a real shell are called stars, and where each one is laid decides where it goes in the sky. Pack one, close it, light it, and then wait, because the climb takes as long as it really does and the bang arrives after the light.

## How to use it

- **Tap the sky** and the chosen shell climbs from a barge and opens there. The row of small round pictures chooses which one.
- **Open it** puts the shell on the bench. Pick what the stars burn as, what they turn into, and what they do: **Plain**, **Tail**, **Willow**, **Blink**, **Crackle** or **Split**.
- **Round** fills whole layers. Tap a ring to fill it, and tap again to empty it. **Flat** lets you draw a picture with your finger. Then press **Close and light**.
- **Show** has an 80-second show, a rehearsal of midnight, and **Your words**, which writes up to 24 characters across the sky.
- **Hold still** to slow time. **Drag** to walk around the lake and rise above it, and pinch or scroll to come closer.
- **Picture** makes a two-second exposure to save. **Copy a link** shares whatever you sent up last, so a message can go up when someone opens it.
- On New Year's Eve, a page left open counts down the last ten seconds and starts the show at midnight on your own clock. If your phone was asleep for it, the new year goes up when you come back that day.
- On a keyboard, space lights a shell and the arrow keys walk around.

## How it works

**The stars** burn from the outside in, so they get lighter and the air stops them sooner. Each flight is stepped with quadratic drag and gravity for four shell sizes, two kinds of star, 17 angles and five speeds, and stored as a texture. The vertex shader reads a star's place straight from the clock, which is why time can slow down. Bursting speed is solved so that each size opens as wide as a real one. For a No. 10 shell, 30 cm across, that comes to 111 meters a second.

**The colors** start from the wavelengths that strontium, calcium, sodium, barium and copper give off, summed through an approximation of the eye's response. Charcoal sparks follow Wien's law as they cool.

**The light** of up to eight bursts falls on the hills, on the smoke and on the lake. The lake looks up its reflections in the finished sky, through nine sets of small waves.

**The sound** is made in the browser from noise and a pressure pulse, and waits until it would have reached you. The echo comes from the same hills you see: about sixteen thousand patches of slope, each with its distance and the way it faces.

## Notes

- Picture shells are packed flat, so from the side a heart is a line. Real crews sometimes send up two in the hope that one faces the crowd. **Let flat ones tumble** leaves it to chance here as well.
- Shell sizes, heights and widths are set to match published figures for Japanese shells.
- Both shows were checked for flashing, 30 frames a second from start to finish. No large part of the picture flashed quickly in either one. With reduced motion turned on, nothing blinks or crackles and the shows are thinner.
- The bangs are turned down and the echoes turned up, so that a phone can play both.
- Simplified: stars do not collide, plain ones leave no smoke trail, and smoke is drawn as drifting puffs. The page leaves out what real fireworks are made of and how they are built.
- Shells you pack are kept in your own browser. To remove one, open it, choose **Empty**, and go back.
- Needs WebGL2 with floating-point render targets. There is no sound until you touch it.
- Typeface: Kaisei Decol, embedded under the SIL Open Font License.
