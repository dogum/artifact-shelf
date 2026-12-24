---
title: "By Its Own Light"
summary: "A candle flame simulated live in 3D from the physics of burning wax, and the only light on the page. Blow it out and your eyes have to adjust."
shelf: simulations
tags: [candle, combustion, fluid-dynamics, soot, schlieren, webgl]
made: 2026-12-24
status: published
stage: tall
featured: true
autorun: true
capture_click: "#ask button"
capture_wait: 150000
---

A candle on a dark table, beside a snowy window and a printed sheet. The flame is a three-dimensional combustion simulation that runs in the browser, and its computed light is the only light in the room, so the words on the sheet can be read only while it burns. Blow it out and the room goes black, then your eyes adjust and the moonlight comes up. Eight sheets take the candle through experiments from Michael Faraday's Christmas lectures of 1860, all on the same running flame.

## How to use it

- **Strike a match** lights the wick. **Match**, **Blow** and **Sound** stay in the corner, and **M** and **B** do the first two from the keyboard.
- **Press and hold** anywhere in the room to blow, from whichever side of the candle you press. A longer hold blows harder. Opened in its own tab, the first sheet also offers **Use your breath**, which listens to the microphone.
- **Drag a lit match** by its head or its stick. It burns out after about 15 seconds.
- Turn the sheets with the arrow keys, the numbers **1** to **8**, or the links at the foot of the paper:
  - **2 The smoke**: blow the candle out, then touch the match to the white thread above the wick. The flame runs down it and lights the candle again.
  - **3 The inside**: cut the flame in half and see **Heat**, **Wax vapour**, **Oxygen** or **Soot**. Point at the cut to read the temperature and the gas there.
  - **4 The light**: **Stop the soot** and the flame turns blue and stops lighting the room, though its heat hardly changes. **Lower the gauze** cuts the flame off at the wire, and **Light the smoke above it** holds a match in what comes through, which burns while the match is there.
  - **5 The draught**: **Show the air** is a schlieren view of the hot stream, and **Gravity** runs from none to 2.5 g. In orbit the flame becomes a dim blue dome.
  - **6 The air**: **Cover it** with a bell jar and watch the oxygen fall until the flame goes out.
  - **7 Company**: one, two or three candles, with a trace of their light and a count of how often they beat.
  - **8 The bench**: sliders for wick length, oxygen, draught and the speed of time, beside a table that compares the running flame with laboratory measurements.

## How it works

The gas is solved as a low-Mach reacting flow on a staggered (MAC) grid of 64 × 64 × 128 cells, 1.25 mm on a side, at 240 steps a second. Smaller grids are used where the graphics card is slower. Every stage is a WebGL2 fragment pass over a volume stored as an atlas of slices: semi-Lagrangian transport with a MacCormack correction in the cold smoke, conduction and diffusion one axis at a time with ρD ∝ T^0.7, chemistry, buoyancy, and a variable-density pressure solve by Chebyshev-accelerated Jacobi iteration. The divergence is set by heat release and evaporation, so burning gas really expands.

Four numbers are carried in each cell: temperature, mixture fraction, unburnt fuel and soot. Oxygen follows from the last three by conservation of atoms. Paraffin burns in one Arrhenius step wherever fuel, oxygen and a high enough flame temperature meet. Soot starts slowly in hot, fuel-rich gas, grows on itself, burns off where oxygen reaches it and cools the flame by radiation. The wick is a small lump of hot wax whose evaporation follows Clausius–Clapeyron: the flame heats the wick, the wick feeds the flame, and the burning rate settles by itself. Nothing in the code draws a teardrop, a dome, a puff or a train of fire.

The flame is drawn by ray marching the volume with tricubic filtering. Its yellow is Planck's law with a 1/λ soot emissivity, run through the CIE colour-matching functions at the computed temperature. Its blue is placed where the mixture is stoichiometric. Totals for each horizontal slice are read back from the card a frame or two late and become six lights strung up the height of the flame, which light the table, the brass, the wax and the paper with inverse-square falloff and soft shadows. The candlestick is a signed distance field, marched once and kept as a G-buffer until the view changes. The exposure follows a simple model of the eye: quick to adjust to light, slow to adjust to dark, and losing colour in the dark. The type is ordinary HTML set to multiply over the canvas, so it is only as readable as the light on the paper allows.

## Notes

- Set beside measurement: the page's candle burns 1.86 mg of wax a second, gives off 78 W and stands 37 mm high on the largest grid. Hamins, Bundy and Dillon (NIST, 2005) measured 1.75 mg/s, 77 ± 9 W and 42 ± 1 mm for a 21 mm paraffin taper. Three flames together beat 8.2 times a second here on the middle grid; Gergely and others (2022) report roughly 8 to 11.5 for compact bundles of real candles.
- Four things are set by hand to agree with real candles: the wick's heat transfer, the soot growth rate, the speed at which flame runs along a stream of vapour, and the oxygen level at which a candle goes out (about 16 per cent). The wick's was adjusted to give NIST's burning rate, so the agreement in wax burnt and heat is a fit, and the flame height and the beat are the fairer tests. The heat of combustion is NIST's measured value.
- The sharper MacCormack transport is kept to cold smoke on purpose. Used in the hot gas as well, it made even a single flame flicker at about 10 times a second, which a real candle in still air does not do.
- Left out: detailed chemistry, the air outside a box about 8 cm across, the slow shortening of the candle, and the flow of melted wax. The fog in the jar is drawn from the amount of wax burnt.
- When several flames beat together, the room's share of the flicker is limited to about a tenth so that the page does not flash. With reduced motion set, it is limited further and the snow slows down.
- The quotations are from Faraday's *The Chemical History of a Candle* (1861). The blue dome in weightlessness was filmed on the Space Shuttle in 1992 (Dietrich, Ross and T'ien, NASA).
- The microphone works only when the piece is opened by itself, since the frame on this page does not pass it through. Needs WebGL2 with floating-point render targets; without them the sheets can still be read on plain paper.
- Typefaces: Old Standard TT, Abril Fatface and Stint Ultra Condensed, embedded under the SIL Open Font License.
