---
title: "Small Weather"
summary: "A snow globe with simulated water inside. Turn it over, spin it, shake your phone or let the water out, and 24,000 flakes follow the currents."
shelf: simulations
tags: [fluid-simulation, snow, refraction, particles, device-motion, webgl]
made: 2026-12-25
status: published
stage: tall
featured: true
autorun: true
capture_wait: 5000
---

A snow globe on a table before sunrise, with a cottage, some fir trees and a snowman in it. The water inside is simulated, and so is every flake. The four pages show what the water does: it holds the snow up, it makes the village look bigger, and when you stop a spin it sweeps the snow into the middle.

## How to use it

- **Drag the globe** to turn it. Drag downwards to tip it over, hold it there while the snow falls to the top, then let go. Drag quickly from side to side to shake it.
- **Motion** (on phones) uses the phone's own sensors, so that shaking or turning the phone shakes or turns the globe. Where a browser or app won't pass the readings on, the button becomes **Shake** and does it for you.
- **Next**, or **N**, moves on. On the second page, **Water** lets the water out and puts it back.
- On the third, flick the globe sideways to spin it, then put a finger on it to stop it.
- On the last, engrave the plate and choose what falls: snow, petals, leaves or tinsel. **Copy link** makes a link that opens with your words on the plate.
- From the keyboard, hold the arrow keys to turn the globe and press **S** to shake it.
- **Music** winds up a music box.

## How it works

The water is solved on a grid of 23,000 cells, two millimetres across, in a frame that turns with the glass. Each step carries the flow along with itself (MacCormack advection), adds the forces that come from the turning, and then takes off the pressure that would squeeze any cell, by red-black relaxation. The Coriolis force is applied as an exact rotation, because adding it as a push feeds energy into the water until it runs away.

Each flake sinks at its own speed, goes where the water goes, and drags a little water down with it. It lies still when it lands on ground, a roof, a branch or other flakes, and moves again when whatever held it up is no longer below it or the water runs fast enough to lift it. That is all the snow knows, so it heaps in the top of the glass when the globe is turned over.

Everything inside is seen through a ball of water. For each flake and each corner of the village, the graphics card finds the spot on the glass where its light comes out towards the eye, by halving the interval and bending the line of sight with Snell's law each time. The room behind is seen through two refractions, which is why it hangs upside down.

With **Motion** on, the phone's accelerometer gives gravity less the push of the hand, and its gyroscope gives the turning. Those are the two things the equations need, so they go straight in.

## Notes

- Shaken in a perfectly straight line, the water in a full globe can't move relative to the glass. The simulation gives exactly zero for this. The twist of a wrist is what stirs it.
- In a test with a hard spin and a sudden stop, the share of the snow within 12 mm of the middle went from 17% to 39% in one second. It is the effect seen with tea leaves in a stirred cup, which James Thomson explained in 1857 and Albert Einstein in 1926. Nothing in the code sends the snow there.
- Through the water, things at the middle of the globe look 1.33 times their size, more at the back and less at the front.
- The grid is too coarse for the smallest swirls, so the water acts a little thicker than real water. Flakes pass through each other until they land. The glass is taken to be too thin to bend light. The water leaves and returns all at once.
- Set by eye: how fast the flakes sink, and how fast water must run to lift them.
- Water-filled globes with falling white powder were shown in Paris in 1878. Erwin Perzy of Vienna made his first in 1900, while trying to build a brighter lamp for surgeons.
- The music is "Stille Nacht" by Franz Xaver Gruber, 1818, played by synthesised chimes.
- Sensor readings are used on the page and sent nowhere.
- Needs WebGL2 with floating-point render targets. With reduced motion set, the globe rights itself without swaying.
- Typeface: Marcellus, by Brian J. Bonislawsky, embedded under the SIL Open Font License.
