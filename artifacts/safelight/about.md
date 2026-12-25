---
title: "Safelight"
summary: "A darkroom under a red lamp. Expose a negative or your own photo, rock the tray, and a black and white print comes up from simulated silver."
shelf: simulations
tags: [photography, darkroom, chemistry, shallow-water, webgl, caustics]
made: 2026-12-25
status: published
stage: tall
featured: true
autorun: true
capture_click: "#b2"
capture_wait: 240000
---

A photographer's darkroom, with an enlarger, three trays and a red lamp. Shine a negative on a blank sheet of paper and nothing shows. Slide the sheet into the developer, rock the tray, and the picture comes up. Every point on the paper keeps its own count of light, silver, developer and bromide, so the print can be pale, heavy or ruined, depending on what was done to it.

## How to use it

- **Expose.** Pick a frame from the strip of film, or press **Your photo** to use one of your own. The page turns it into a negative and it stays on your device. Set the seconds with − and +, and the contrast with the slider, then press **Expose**. **Show me** does the first part for you.
- Hold a finger on the picture while the lamp is on to keep light off that part. Afterwards, **Add light** gives more to one spot, through a hole in a card.
- **Develop.** Drag back and forth to rock the tray, or use the arrow keys. Tap the liquid to make a ripple. Press **Stop** when the print looks right.
- **Stop** and **Fix.** Rock the fixer too; it works faster when it moves. When the count reaches 100%, press **Light on**.
- **Hang it up** pegs the print on the line. **Picture** opens a copy to save. Drag along the line to see earlier prints.
- **Light** switches on the white lamp at any time. Before the paper is fixed, that spoils it.

## How it works

**The paper** is a 960 by 1,200 grid on the graphics card. A silver halide grain can be developed once it has caught sixteen photons, and the share of grains that have is a Poisson sum over a spread of grain sizes. There are three emulsions, alike except for how much green light they notice, as in real variable-contrast paper. The contrast slider changes the balance of green and blue in the lamp. No tone curve is applied anywhere.

**The developer** is a pair of rate equations with local chemistry. Grains start, then grow. Growing uses up developer and releases bromide, which slows it down, and both spread sideways through the wet coating. Fresh developer arrives faster where the liquid is moving. Fixer dissolves the halide that is left. White light prints out unfixed halide as a dull mauve.

**The liquid** obeys the shallow water equations on a 72 by 88 grid. Tipping the tray adds a slope, and the waves carry the sheet about. The sheet itself is 99 points held at fixed distances, with a stiffness against folding. Light from the lamp is refracted through the surface to find where it gathers on the bottom.

**The room** is about 12,000 vertices of real geometry. Its light was worked out beforehand with a small path tracer, once for each of three lamps, and stored in one gray picture. The enlarger's beam is marched live through dusty air, with the negative, and whatever is held under the lens, in its way.

## Notes

- Contrast was measured on finished prints of a gray wedge, after one minute in moving developer. The seven whole filter steps gave ISO ranges of 197, 165, 131, 109, 91, 60 and 43. Ilford's data sheet for Multigrade IV RC lists 180, 160, 130, 110, 90, 60 and 40. The model was fitted to that table; the softest step is the furthest off.
- A tipped tray sloshes from side to side in 1.34 seconds. Shallow-water theory gives 1.33 for that width and depth.
- The trays run at three times life. The picture starts to show after about eight seconds of tray time and is nearly complete after a minute.
- The seven negatives are photographs of seven other pieces on this shelf.
- Simplified: a print flashed with light halfway goes gray and then black, without the pale outlines of a real solarized print. The smallest ripples are drawn on, not solved. Eyes adjusting to the light are a change of exposure.
- Needs WebGL2 with floating-point render targets. With reduced motion set, the camera holds still and the paper moves between trays faster.
- Typefaces: Sofia Sans Semi Condensed and Extra Condensed, embedded under the SIL Open Font License.
