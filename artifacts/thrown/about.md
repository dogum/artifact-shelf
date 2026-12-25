---
title: "Thrown"
summary: "Throw a bowl on a potter’s wheel, glaze and fire it, drop it, then mend it with gold. The clay, the glaze, the cracks and its ring are simulated."
shelf: simulations
tags: [fracture, finite-elements, pottery, kintsugi, thin-film-flow, webgl]
made: 2026-12-25
status: published
stage: tall
featured: true
autorun: true
capture_click: "#ex"
capture_wait: 30000
---

A lump of wet clay on a potter's wheel. Press it, open it and pull it up with a finger, choose a glaze, and watch it melt in the kiln. Then lift the bowl and let go. It breaks along cracks worked out from the way it landed, and the last step is to fit the pieces together and lay gold along the joins. Drop it again and the old gold stays.

## How to use it

- **Throw.** Press down in the middle of the clay, drag outward to open it, then hold the wall and pull it up a few times. Drag the wall in or out to shape it. **Show me** throws one for you. **Cut it off** when you like it.
- **Glaze.** Pick one of six. Each goes on as powder, in the wrong color. Drag on the bowl to lay it on thicker, then press **Fire it**.
- **Fire.** At 1,280 °C, hold a finger down to keep the kiln hot. The longer it soaks, the further the glaze runs.
- **Break.** Tap the bowl to hear it ring. Drag it up and let go, or press **Drop it**. From a low height it may hold.
- **Mend.** Tap the pieces, or drag them, to put them back. Then hold a finger on a crack and the gold runs along it.
- To see where it ends, tap **Mend** at the top before you start. There is one made earlier.
- Drag the background to look round. The arrow keys turn the pot, and **Picture** makes an image to save.

## How it works

**The clay** is a yield-stress fluid: it holds still until the stress passes a limit, then it flows, and its volume never changes. A pot is round, so half a cross-section is enough. That half is a grid of 480 finite elements, and every step solves all the forces in it at once with a banded Cholesky factorization. A finger touches only a short arc of the turning ring, so the clay under it gives way at a fraction of the force the whole ring could stand. Without that, pulling a wall up tears it off at the base.

**The glaze** is a thin film on a grid of 65,536 cells wrapped round the pot. It creeps downhill at a speed that goes with the square of its depth and with the temperature, drains off the lip, fills the finger marks and pools on the floor. Its color comes from its depth: light is absorbed on the way through it and back.

**The break** uses peridynamics. The fired wall becomes several thousand points in two layers, each joined by stiff springs to everything within eight millimeters. The bowl lands at the speed its height gives it, stress waves run through the springs, and a spring stretched past its limit snaps for good. The limit comes from the toughness of stoneware. The cracks are the snapped springs, and the pieces are whatever is still joined. Each piece leaves with the speed and spin of its own points and falls as a rigid body.

**The ring** comes from the same springs. The bowl is set trembling in its slowest shape, with two waves round the lip, and timed.

## Notes

- The ring method was checked on a plain ring of stoneware, where the textbook gives 1,246 Hz. It gave 1,301.
- The crack fronts in the simulation covered 3 to 6 cm from the first break at about 2 km/s. The whole break takes under 0.4 thousandths of a second and is shown about 9,000 times slower.
- In a test of 30 drops from 95 cm, over six different pots, every one broke, into 3 to 10 pieces.
- At full heat the pot and the bricks glow alike and the pot nearly disappears. As the kiln cools, the pot stays brighter than the bricks for a while.
- An old mend is given 62% of the strength of the clay around it. That figure is set by eye, as are the colors of the glazes.
- Simplified: the clay is a perfect ring, so it can sag or fold but not wobble off its center. Trimming, drying and the first firing are not simulated. Falling pieces touch each other through small round pads. The gold runs along the joins by itself, where a mender would brush lacquer and dust it.
- Kintsugi means golden joinery. The story that it began with the shogun Ashikaga Yoshimasa's cracked tea bowl, sent to China and returned with metal staples, is a legend.
- Needs WebGL2 with floating-point render targets. With reduced motion set, the long scenes are shorter and the pot does not turn by itself.
- Typefaces: Shippori Mincho and Zen Kaku Gothic New, embedded under the SIL Open Font License.
