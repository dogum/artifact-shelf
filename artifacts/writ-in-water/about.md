---
title: "Writ in Water"
summary: "Words cut into a beach, and a live river that washes them out to sea. Write your name, let the water take it, then cut the delta open to find it."
shelf: simulations
tags: [river, erosion, shallow-water, sediment-transport, stratigraphy, webgl]
made: 2026-12-24
status: published
stage: tall
featured: true
autorun: true
capture_click: "[data-t=water]"
capture_wait: 240000
---

A beach seen from above in low sun, with the title cut into red sand and the sea below it. Touch the sand and a spring starts; the river it makes fills the letters, breaks them up and carries the red sand down to build a delta. A wave comes up the beach to turn each page and leaves the next words behind it. The channels, bars and layers all come out of a simulation of water moving sand, and nothing about their shape is drawn in advance.

## How to use it

- **Touch the sand** to start a spring. Drag to move it, or touch the spring again to stop it.
- **Next wave** turns the page. **Back** goes to the page before.
- The tools sit at the foot of the page and appear as each page needs them. The keys **1** to **6** pick them, and **N** sends the next wave.
  - **Write** cuts a groove in blue sand with your finger. On the second page, write your name.
  - **Cut** draws a line across the ground and shows the sand under it from the side, layer by layer. Try it across the delta after the river has taken your name.
  - **Sow** scatters seeds. The plants hold the banks, and a braided river gathers into fewer, deeper channels.
  - **Heap** piles up sand. Build a dam, fill the space behind it with **Water**, and wait for it to spill.
  - **Sea** drags the sea level up or down. It is on the last page, an empty beach with every tool.
- **Sound** adds a brook, the sea and the wave. It is off until you ask for it.

## How it works

The water is the two-dimensional shallow-water equations on a square grid with cells 5.5 cm across, about 60,000 of them on a phone and 77,000 on a wide screen, stepped 325 times a second. Fluxes come from an HLL Riemann solver with minmod-limited reconstruction, and the bed is handled by hydrostatic reconstruction in Chen and Noelle's form, so still water stays still and thin sheets run downhill properly. Each step is one WebGL2 fragment pass. The state is kept as float bits in integer textures, which every WebGL2 device can draw to, phones included.

Sand is carried by the water and exchanged with the bed. How much the water can hold follows Engelund and Hansen's transport formula above Shields' threshold. Sand steeper than its angle of repose slides, and grains already moving drift downhill. From those rules come scour where channels meet, bars that split the flow, standing waves over ripples in the bed, and a delta front that builds out to sea. Dye travels with the grains, so the red of the title and the blue of your name go wherever their sand goes.

The page also keeps what lies underneath. Every cell has 48 slabs, 8 mm thick, that record the colour of the sand, when it was laid down and how fast the water was moving. Erosion digs back into those slabs and picks up what it finds. **Cut** draws them from the side, with a dark line for every few seconds of deposit.

The view is a ray-marched height field lit by a sun 17 degrees up. The large waves, shorelines and wet sand come from the simulation. Ripples, glints, foam and the nets of light on the bottom are painted on top and carried along by the computed current.

## Notes

- Over 20,000 steps the sand in the bed and the water together stayed the same to about one part in 100,000.
- The sand moves 62 times faster than it should for the water, a common shortcut in river modelling, and time runs at about two and a half times real speed. Heights are drawn 1.7 times too tall, and the dye is shown much stronger than its true concentration.
- The wave that turns the page is real water in the same solver, pushed uphill by tilting gravity. It swaps the old beach for the new one as it passes, and what it leaves behind soaks away faster than it would in sand.
- Plant growth, and how much plants strengthen the sand, are set by hand. The idea is from experiments at St. Anthony Falls Laboratory, where alfalfa sown between floods turned a braided stream into a single channel (Tal and Paola, *Geology*, 2007).
- The river has not been checked against a measured one. The ripples in the bed are only a few cells long, so their spacing depends partly on the grid.
- Keats asked for "Here lies one whose name was writ in water" on his grave. He died in Rome in February 1821, aged 25.
- Needs WebGL2 with floating-point render targets. With reduced motion set, pages fade instead of being turned by the wave.
- Typeface: Goudy Bookletter 1911 by Barry Schwartz, embedded under the SIL Open Font License.
