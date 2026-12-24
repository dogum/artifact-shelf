---
title: "Breath Figures"
summary: "A cold window at night with thousands of simulated water drops. Breathe on it to bring back hidden writing, then watch drops run and frost spread."
shelf: simulations
tags: [condensation, water-drops, frost, percolation, particle-simulation, webgl]
made: 2026-12-24
status: published
stage: tall
featured: true
autorun: true
capture_wait: 800
---

A window at night, with a snowy village on the other side and your breath on this one. The mist fades and takes the writing with it, but the finger's trace stays on the glass, and breathing there again brings it back. Every drop big enough to see is followed as it swells, merges with its neighbours, runs down the pane or freezes.

## How to use it

- **Press and hold** on the glass to breathe on it. From the keyboard, hold **B**.
- **Drag** to write in the mist. A tap leaves a dot. When the mist has gone, breathe on the same place to see it again.
- **Next window**, or **N**, moves on. There are five: hidden writing, your own writing, drops that merge and run, frost, and one that keeps whatever you wrote.
- In the third window, keep breathing until the drops run, then drag to move a magnifier over them. Each drop holds the village upside down.
- In the fourth, draw a line ahead of the frost to stop it, or breathe on the ice to melt it.
- **Wipe** clears the glass and its writing. **Sound** is off until you ask for it.

## How it works

Up to 30,000 drops are kept as a list on the processor. Vapour lands on each at a rate that goes as one over its radius, so small drops thicken fastest. A spatial hash finds the ones that touch, and those merge into one drop holding the water of both. A drop too heavy for its grip on the glass slides, swallows what it meets, and leaves a clear track with a few small beads in it. Mist too fine to see as drops is a texture on the graphics card that follows the same breath.

Writing works by refusing drops. Where a finger has been, the glass takes water as a flat film instead of beads, and a film is clear while beads scatter light. The strokes are kept after the mist has gone, so the next breath settles around them.

Frost crosses the pane as percolation, from drop to drop. A frozen drop draws water out of its neighbours and builds a bridge of ice towards each. If the gap is less than 2.3 times the radius of the drop, the bridge arrives and the drop freezes. If the gap is wider, the drop dries up first and the frost stops there. A line drawn with a finger is a gap no drop beside it can bridge.

Each drop is drawn as a small lens: its slope bends the view, so the village appears inside it inverted and shrunk. The village itself is painted once with Canvas 2D, in two sheets, one for the paint and one for the lights.

## Notes

- John Aitken showed in 1893 that a flame passed over clean glass leaves a path that appears when you breathe on it. Lord Rayleigh wrote about the effect in *Nature* in May 1911, under the title "Breath Figures".
- The frost rule follows work on ice bridges between supercooled drops by Guadarrama-Cetina and colleagues (2013) and by Nath, Ahmadi and Boreyko (2020). The figure of 2.3 is a setting chosen for this window and was not taken from their measurements.
- Set by eye: how fast the glass dries, how heavy a drop must be before it slides, and the path a sliding drop wanders along. Real frost takes minutes or hours to cross a window.
- The path of the frost is worked out drop by drop. The feathers are drawn, one for each drop that freezes.
- Writing needs a finger, a pen or a mouse. The other steps can be done from the keyboard, apart from the magnifier.
- Needs WebGL2. With reduced motion set, the windows change at once.
- Typeface: Spectral, by Production Type, embedded under the SIL Open Font License.
