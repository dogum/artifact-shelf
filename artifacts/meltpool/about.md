---
title: "Meltpool"
summary: "A physics sandbox where water, ice, lava, fire, oil, sand and machines all act on each other. Build, pour, burn, freeze it, and send it as a link."
shelf: simulations
tags: [webgpu, wasm, rust, fluid-dynamics, sandbox, ray-tracing]
made: 2026-12-28
updated: 2026-12-30
status: published
featured: true
autorun: false
capture_poster: own
---

A tiled tank with its front cut away, and a red-hot steel ball about to land on floating ice. Water, ice, lava, rock, oil, honey, sand, jelly, wood and steel are all in one simulation, so each of them can float, sink, melt, burn or carry any other. Add things, pour things, set them alight, and send the result to someone as a link.

## How to use it

- **Scenes** along the bottom are eleven places to start: **Hot ball on ice**, **Lava**, **Bonfire**, **Water wheel**, **Paddle boat**, **Oil, water, honey**, **Wind**, **Flood**, **What floats**, **Four materials** and an **Empty tank**. Your own scene is kept when you switch, and **Undo** brings it back.
- **The tools** are on the left, and each has a key:
  - **Select** (`V`) and **Push** (`G`) move things. With **Select**, drag a thing to pull it, use its arrows and turning handle to place it, and change what it is made of on the right.
  - **Pour** (`P`) runs water, lava, oil, honey, sand, jelly, ice or rock from wherever you hold. **Tap** (`T`) and **Drain** (`D`) keep running after you let go.
  - **Add** (`A`) has crates, balls, logs, basins and pipes; motor wheels, water wheels, propellers, fans, a seesaw, a paddle boat and a sail raft; walls, ramps and troughs; and blocks of every material.
  - **Heat** (`H`) lights wood and boils water. **Freeze** (`F`) makes ice out of the pool. **Cut** (`C`) goes through ice, rock, sand and jelly, and **Erase** (`E`) removes what it touches.
  - **Probe** (`M`) measures temperature, pressure, speed and water level where you click, and draws them as a graph.
- **Room**, on the right, sets the size of the tank, gravity from none to Jupiter's, the air temperature, and how much faster heat runs than motion.
- Drag outside the tank to turn the view, or use the right button. The wheel or a pinch zooms, `Space` pauses, and `Ctrl Z` undoes. Everything can be built while paused.
- **Share** copies a link that holds the whole scene, saves it as a file, takes a photo or records a clip.
- **Challenges** has six puzzles, such as raising a steel ball off the floor of the pool and lighting a crate across the water without the flame tool.

## How it works

The engine is about ten thousand lines of Rust and WGSL, compiled to WebAssembly and run on the graphics card through WebGPU. Particles carry the material and a grid works out the forces, with an affine particle-in-cell transfer between the two. All the materials enter one pressure equation with their real weights, solved by multigrid, which is why any of them can hold up or push away any other. Thick liquids such as honey and lava have their shear solved implicitly, so they stay calm however thick they get.

Ice and rock are rigid grains joined by bonds. The load on every bond is worked out at each step, a bond that carries too much lets go, and its neighbours take the load, so cracks run by themselves. Water that freezes and lava that sets form new grains that weld to their neighbours, and hold on to whatever they set around, so enough ice will carry a steel ball up off the floor. Crates, wheels and the rest collide through a contact solver that remembers what it has already pushed, which is what lets a stack of logs stand still. Hinges, motors and welds go through the same solver.

Heat is kept as energy, so melting and boiling take the right amount of it. Wood warms, dries and chars in small patches over its surface. Past about 300 °C a patch gives off vapour, and the vapour burns as it mixes with the air, warming that air and the next patch. Smoke, steam and flames share one flow of air. The picture is ray traced through distance fields made from the particles, with refraction in the water, oil and ice, light focused on the floor, and lava and flames lighting the tiles around them.

## Notes

- It needs WebGPU, which current versions of Chrome, Edge and Safari have on most computers and recent phones. The page times your graphics card when it opens and picks a number of particles to suit, from 37 thousand to 1.7 million. **Settings** goes up to 4 million and has a speed test.
- Heat between solids and liquids runs 60 times faster than motion, or a steel ball would take many minutes to cool. The slider under **Room** goes down to real speed. Flames, smoke and steam run in real time.
- Thirty-three checks compare the engine with answers worked out by hand, and all of them pass on the software graphics driver it was developed on. A crate half as dense as water floats with its middle 0.527 m up, where 0.524 is exact. A plank on a hinge swings in 1.330 s, as the formula says. Rock that sets in water ends at 44.8 °C against 44.3, and burning wood gives off 280 of the 287 kJ in it. The loosest is a drain, which follows Torricelli's law to within 6%.
- Left out: steam moves the air but does not push on water, so nothing explodes. Ice and rock break between their grains, never through one. The finest ripples only bend light.
- A link carries the scene in coarse cubes so that it stays short enough to send. A saved file is finer. Both open with the liquids at rest. Neither goes through a server, because the scene is in the address itself.
- The source, with the checks, is in this repository's [workshop](https://github.com/dogum/artifact-shelf/tree/main/workshop/meltpool). It is built on [wgpu](https://github.com/gfx-rs/wgpu) and [wasm-bindgen](https://github.com/wasm-bindgen/wasm-bindgen), both MIT or Apache-2.0. The typeface is Barlow, embedded under the SIL Open Font License.
