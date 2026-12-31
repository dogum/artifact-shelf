# Meltpool

**A physics sandbox for the browser where water, ice, lava, fire, oil, sand and machines all act on each other. Rust, WebAssembly and WebGPU.**

Drop a red-hot steel ball on ice. Pour lava in the pool and let it build an island. Burn down a tower and put it out with a tap. Set a water wheel turning, hang a sail on a raft and point a fan at it. Everything in the tank is worked out together: what floats, what melts, what catches fire and what gets pushed out of the way.

This folder is the source. The page built from it is [`artifacts/meltpool/index.html`](../../artifacts/meltpool/index.html), one HTML file with the engine inside, on the shelf at <https://dogum.github.io/artifact-shelf/a/meltpool/>.

## Build it

You need Rust, the `wasm32-unknown-unknown` target, wasm-bindgen 0.2.131 and Node 20 or later.

```sh
rustup target add wasm32-unknown-unknown
cargo install wasm-bindgen-cli --version 0.2.131 --locked
```

From the root of the shelf, this builds the page, stamps it with a hash of this source and puts it on the shelf:

```sh
npm run workshop -- meltpool
```

From this folder, `./build-web.sh` does only the build and leaves `dist/index.html`. After changing nothing but the page (`web/`), `node web/pack.mjs dist/engine dist/index.html` is enough.

The engine also runs without a browser, through Metal, Vulkan or DX12. This opens a scene in a native window, with a grid of 4 cm cells:

```sh
cargo run --release -p meltpool-desktop -- quench 0.04
```

| Cell | Particles in the first scene |
|---|---|
| 0.1 m | 64 thousand |
| 0.06 m | 293 thousand |
| 0.05 m | 510 thousand |
| 0.04 m | 1.0 million |
| 0.0333 m | 1.7 million |
| 0.025 m | 4.1 million |

## What is where

```
crates/meltpool/       the engine: src/*.rs sets up and runs the passes, src/shaders/*.wgsl are the passes
crates/web/            the engine's side of the page (wasm-bindgen)
crates/desktop/        a native window
crates/checks/         the physics checks, and tools that take stills and time each stage
web/page.html          the Studio: markup, studio.css and js/, joined into one script in order
web/pack.mjs           puts page, fonts, engine and poster into one HTML file
workshop.json          tells the shelf how to build this
```

## How it works

Particles carry the material. A grid works out the forces. Each frame takes two to seven steps, depending on how fine the grid is and how fast things move, and each step goes like this:

| Stage | Shader | What happens |
|---|---|---|
| Sort | `sort.wgsl` | Particles are listed by 4×4×4 block, so each block can be added up in fast local memory. |
| Particles to grid | `spread.wgsl` | Momentum, mass and volume go to the faces and centres of the cells. |
| Thickness | `flow.wgsl` | Honey, oil and lava resist being sheared. Solved for the end of the step, so it stays calm however thick they get. |
| Pressure | `press.wgsl` | One multigrid solve finds the pressure that stops volume piling up anywhere. |
| Push | `flow.wgsl`, `rigid.wgsl` | That pressure moves the liquids, the bodies and every grain of ice and rock, each by its share of the space. |
| Contacts and hinges | `rigid.wgsl` | Things that touch are found once, then worked out together over several rounds, along with hinges and motors. |
| Cracks | `rigid.wgsl` | The load on every bond between grains is worked out. Overloaded bonds let go. |
| Grid to particles | `flow.wgsl` | Particles take their new motion and move. |

Once a frame, `heat.wgsl` conducts, melts, freezes, sets and boils, `fire.wgsl` warms, dries and chars the skin of every body, and `gas.wgsl` moves the air with its steam, smoke and flames.

**One pressure holds everything apart.** Water, ice, sand, jelly, lava and steel all enter the same equation, with their real weights, so any of them can carry, push or drown any other. Liquids do not compress. Steps are limited by how fast things move, not by the speed of sound. A gap with water on top of it closes, so a splash does not leave the pool swollen.

**Pressure is shared by volume.** A face that is half steel and half water gives half its push to each. That is what keeps momentum when a ball hits ice in mid-air.

**Ice and rock are piles of rigid grains with bonds between them.** Grains that are still joined move as one. The force each bond carries is solved for every step, and a bond that breaks loads its neighbours more, so cracks run. Each grain's mass, centre and inertia come from whichever particles still belong to it, so melting needs no special case. Water that freezes and lava that sets start new grains, which weld to the ones beside them.

**Things stack because contacts remember.** Each contact keeps the total push it has given so far and may take some of it back, which is what lets a pile of logs stand still. Bodies touch at corners first, and along their edges when the corners miss.

**Fire is in the air.** Every body has a skin of small patches that warm up, dry and char one by one. A patch of wood past about 300 °C gives off vapour. The vapour burns where it mixes with the air, the heat goes into that air, and some of it lights the next patch. Wet wood has to dry first, which is how water puts a fire out. Hot oil gives off vapour in the same way.

**A full cell weighs what a full cell weighs.** Particles never sit perfectly evenly. If a cell that happens to hold a few more counts as heavier, it sinks, the rule against crowding lifts it again, and a pool left alone churns for ever. So gravity takes a cell that is about full to be exactly full. Pressure still goes by what is really there, or collisions would not keep their momentum.

**Numbers are rounded by the engine, not the hardware.** Particles store their stretch in half precision. Some cards round those to the nearest value and some cut them short, and a jelly built up on the second kind until it exploded. The rounding is now done in the shader, and what a particle can store is always a shape that can exist.

**Heat is counted, not just temperature.** Each particle carries heat content, so the energy it takes to melt or boil is exact. Hot metal follows a simplified boiling curve, including the vapour film that insulates it above about 250 °C.

**A saved scene is a map, not a list of particles.** Undo copies the particle buffers on the graphics card and brings a moment back exactly. A file or a link holds what fills the tank as small cubes of material and temperature, so a scene saved on a fast card opens on a slow one at a coarser grid.

**The picture is ray traced.** `field.wgsl` turns particles into distance fields, `trace.wgsl` follows light through water, oil and honey, from grain to grain inside the ice, and through flames and smoke, `knit.wgsl` and `beams.wgsl` bend a net of light rays through the surface onto the floor, and `post.wgsl` builds a full-size picture out of several smaller ones.

## What is checked

`cargo run --release -p meltpool-checks` compares the engine with answers you can work out with a pencil. Add a name to run one of them. These results are from a software Vulkan driver, so a real GPU will differ in the last digits.

All 34 pass.

| Claim | Expected | Got |
|---|---|---|
| A crate half as dense as water floats half under | 0.524 m (within 0.010) | 0.527 m |
| A square beam that dense rolls until a corner points up | 45.000 degrees (within 8.000) | 44.920 degrees |
| A crate a twentieth as dense stays stable and on top | middle 0.60 to 0.70 m up, slower than 0.3 m/s | 0.625 m up, 0.014 m/s |
| Ice floats with 92% of it under water | 91.700 % (within 2.000) | 91.047 % |
| A still pool stays still and keeps its volume for 12 s | height changes under 0.5%, water slower than 0.005 m/s | -0.01% height, 0.000 m/s |
| A stirred pool settles and stays settled, cold or boiling hot | under 0.03 m/s after 16 s, and still so 8 s later | at 20 C 0.077, 0.020, 0.021 m/s, at 100 C 0.075, 0.021, 0.020 |
| After a hard splash the water goes back to its true level | 828.628 mm deep (within 20.000) | 829.298 mm deep |
| A collision in free fall keeps its momentum | changes by under 1%, or 2% when ice then hits jelly | ice +0.26%, water +0.36%, jelly +0.36%, ice then jelly -1.24%, with 24 to 78% handed over |
| No heat appears or vanishes in a sealed tank | 0.000 % of the heat that moved (within 0.500) | 0.028 % of the heat that moved, after the ball gave up 24% of its heat |
| Ice in warm water ends at the textbook temperature | 33.283 C (within 0.200) | 33.283 C, 0 bits of ice left, no water more than 0.0 C off |
| With heat flow off, nothing melts | 0.000 % melted (within 0.100) | 0.000 % melted |
| Melting ice moves the waterline less than a quarter cell | 0.000 mm of rise (within 20.000) | -4.620 mm of rise, where one grid cell is 80 mm and losing the meltwater would be -38 |
| Sand keeps a slope where water lies flat | sand steeper than 12 degrees, 8 under water, water flatter than 5 | sand 14.9 degrees, 18.7 under water, water 1.2 |
| A thick liquid slows down on a floor as fast as the textbook says | 0.134 m/s after 1 s (within 0.018) | 0.130 m/s after 1 s, from 0.3 m/s; with no thickness 0.300 |
| Oil under water ends up on top of it | oil centred at 0.625 m, water at 0.250 m, 95% of the oil in its layer, give or take a cell | oil 0.637 m, water 0.250 m, 99.8% in its layer |
| A tap fills a tank as fast as its size and speed say | 100.531 litres in 5 s (within 2.011) | 99.539 litres in 5 s, up to 0.50 m |
| A drain empties a tank the way Torricelli says | root of the depth on a straight line (within 8%), then a film of under 1.5% and 1500 particles left | 6.0% off, as a hole of 370 cm^2; 7.8 litres, 506 particles |
| Undo puts every particle back exactly | every byte the same, and it runs on calmly | the same, up to 0.4 m/s later, 6.5 MB kept |
| A saved world opens at another size with as much of everything | as much of each (within 8%), as warm (within 3 C) | Ice 119 to 116 kg, Water 2037 to 2013 kg, Honey 987 to 965 kg, Oil 419 to 394 kg, 5.8% and 1.4 C off, 4500 cubes |
| Flames give off the energy of the wood that is gone | 287 kJ from 1.33 kg of wood (within 5%), and mostly out after a swim | 280 kJ, 1.33 kg lighter, burning 1.00 before and 0.12 after a swim |
| A steel ball made into wood is whole new wood, and back again | 7.78 kg with all its wood left, then 111.0 kg and nothing to burn (within 1%) | 7.78 kg with 100% left, then 111.0 kg |
| Ice and rock can be poured on every grid, from the coarsest up | 45 litres each in 2 s, in lumps, so over 20 | Ice at 120 mm 41, Rock at 120 mm 45, Ice at 100 mm 40, Rock at 100 mm 43, Ice at 75 mm 44, Rock at 75 mm 47, litres |
| A plank on a hinge swings like the textbook says | 1.330 s a swing (within 1%), as wide after 15 s | 1.330 s, 100% as wide |
| A motor turns two bodies against each other, and no more | 0.55 rad/s after 0.5 s, 6.00 in the end, no spin from nowhere, 0.200 m apart | 0.54, 6.00, 0.0% left over, 0.200 m |
| Lava in water turns to rock at the textbook temperature | 44.3 C (within 1.0), all of it rock on the floor, no heat lost | rock 44.8 C, water 44.3 C, 100% set, middle at 0.05 m, heat -0.00% |
| The cursor can drag a crate under, and it pops back up | held at least 0.3 m down, back within 0.08 m | 1.00 m afloat, 0.60 m held, 0.93 m let go |
| Freezing makes ice from pool water, and heating melts it | over 15 cells of ice, floating, no colder than -45 C, then under a third of it | 174 cells at 0.85 m, -23 C, fastest thing 0.5 m/s, then 29 |
| Steel chilled while it lies in water freezes ice on to itself | 19.4 kg of ice (within 20%, as some of the cold ends in slush), all of it in pieces (within 5%) | 16.7 kg, 16.7 kg of it in pieces, ball at -3.4 C |
| Ice lifts the steel ball frozen into it once there is enough of it | on the floor (within a quarter cell) under 55 kg of ice, clear of it by over 0.05 m with 1.4 times the 68 kg it takes | 0.000 m up at first, 0.24 m up with 117 kg |
| One long piece of ice floats up gently, however big | over 7000 cells in one piece, slower than 1 m/s; no splinter past 5 m/s or up to the top | 9469 of 9591 cells in one piece, 0.31 m/s; splinters up to 2.4 m/s and 1.47 m; water up to 2.7 m/s |
| Every scene runs for 8 s with nothing going wild | nothing faster than 12 m/s | 11.2 m/s (layers at 75 mm, 0.50 s), all finite |
| Fine grids stay calm on graphics cards that round down | nothing faster than 12 m/s, jelly under 1.5 m/s once settled | 6.7 m/s, jelly 0.59 m/s, all finite |
| Ice, sand, jelly and a hot ball can join a running scene | ice on top, sand and ball on the floor, nothing broken | ice 0.75 m, sand 0.03 m, ball 0.18 m at 657 C, all finite |

`cargo test -p meltpool --test limits` holds the shaders against the size limits every WebGPU browser is allowed to enforce. It needs no GPU.

## How fast it is

Milliseconds a frame on an RTX 3080, in a browser tab, from the page's own speed test. The test times the worst moment, when the ball crashes through the ice:

| Particles | Physics | Picture | Frames a second |
|---|---|---|---|
| 64,064 | 1.4 | 5.0 | 151 |
| 151,596 | 1.8 | 5.3 | 138 |
| 295,016 | 2.8 | 5.8 | 115 |
| 509,608 | 5.1 | 5.9 | 89 |
| 998,736 | 8.6 | 6.7 | 64 |
| 1,723,504 | 18.3 | 9.0 | 36 |
| 4,088,520 | 48.9 | 10.2 | 17 |

That table was measured on the version before the sandbox. On the software driver used for development the physics of this scene takes as long as it did then, and a whole frame takes 11% longer, because the picture now has shadows, lamps and flames in it. The page times your GPU when it starts and picks a grid to suit. **Settings → Speed test** makes the table for your card, and numbers from other cards are welcome.

## What is simplified

- **Heat is fast.** Solids and liquids trade heat 60 times faster than they move, or a steel ball would take many minutes to cool. There is a slider, down to real speed. Flames, smoke and steam run in real time.
- **Heat flow through water is an effective value** (40 W/m K), standing in for mixing the grid cannot see.
- **Steam moves the air but does not push on water or bodies.** So there are no steam explosions and no steam engines yet. A fan's wind does push on bodies.
- **Lava gets 100 times thicker between runny and set**, at about 1,050 °C. Real lava gets thicker than that.
- **Ice and rock break between grains, never through them.** The grains that a scene starts with are about 17 cm across.
- **Contact is accurate to a fraction of a grid cell.** Two things closer than that feel each other through the pressure.
- **Light grains are led by the water, not the other way round.** Without that, nearly melted splinters and the water around them fling each other about.
- **Files and links hold what is where, not how it was moving.** An opened scene starts with its liquids at rest and its ice whole. Undo keeps everything.
- **Fine ripples are for show.** They bend light and are stirred by splashes, but push on nothing.
- **Limits:** 64 bodies, 1,023 grains of ice and rock, 8 taps, 8 drains and 4 probes at once.

## Not here yet

- A separate Swift and Metal engine. The native build already reaches Metal through wgpu, so a second engine only earns its keep if it adds something this cannot.
- Cloth, electromagnetics, and gas that pushes back.

## Licence

MIT, like the rest of the shelf. The engine is built on [wgpu](https://github.com/gfx-rs/wgpu) (MIT or Apache-2.0) and [wasm-bindgen](https://github.com/wasm-bindgen/wasm-bindgen) (MIT or Apache-2.0). The typeface is Barlow, under the SIL Open Font License (`web/fonts/OFL.txt`).
