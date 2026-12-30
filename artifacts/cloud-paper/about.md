---
title: Cloud Paper
summary: Float ink on a tray, comb it into marbled paper, run it all backwards until the colors un-mix, then peel off the print and bind it into a book.
shelf: simulations
tags: [paper-marbling, ebru, suminagashi, homeomorphism, bookbinding, webgl]
made: 2026-12-30
status: published
stage: tall
featured: true
autorun: true
capture_motion: reduce
capture_wait: 7000
---

A tray of thickened water with ink floating on it, the way marbled endpapers are made. Drop color in, pull a comb through it, then lay a sheet of paper on top and peel the pattern off the water. The tray stores the moves you made and no pixels at all, so it can run in reverse until every color is back in its own drop, and it stays sharp when you zoom in.

## How to use it

- It opens by making a bouquet pattern. Touch the tray at any point to take over.
- **Drop:** tap for a drop, or hold and it keeps spreading. **Spatter** flicks eighteen small ones. The round pots choose the color, and the crossed-out one is clear: it pushes ink aside and leaves bare water.
- **Stylus:** drag to draw a **Needle**, **Stick** or **Broad** tip through the ink.
- **Comb:** swipe any way to pull it across. The teeth can be **Fine**, **Wide**, **Wavy** or **Single**.
- **Rewind** runs every move backwards, the slider scrubs through them, and **Undo** takes back one. Add something after sliding back and the tray carries on from there.
- **Pinch** or **scroll** to zoom, up to 400 times.
- **Patterns** makes one of seven designs while you watch, and **Colors** changes the inks, including those already on the water.
- **Lay the paper**, then drag up on the sheet to peel it. From there you can **Bind it into a book**, **Save picture**, or **Float it again** to see it made from the start. **Sheets** keeps your last twelve.

## How it works

The method is mathematical marbling, worked out by Aubrey Jaffer, Shufang Lu and others. Each move is a function that carries every point of the surface somewhere else and has an inverse. A drop of radius r sends a point at distance d from its center to √(d² + r²), which makes room for the new ink without changing the area of anything already there. A comb slides points along its direction by an amount that fades with distance from the nearest tooth, and the wavy comb does the same along a sine-shaped path. The snails are rotations that die away from a center.

To color a pixel, a fragment shader starts from that spot and works backwards through the list, undoing one move at a time, until it lands inside a drop. That drop's color is the answer. The picture is recomputed from the list at every zoom level, which is why the edges hold, and playing the list in reverse un-mixes the ink. A stylus stroke is a chain of short steps from a divergence-free flow, each inverted with a midpoint rule, so it is very close to reversible and not exact. Each stretch of a stroke carries a bounding circle, and pixels outside it skip the whole stretch.

While something moves, each frame is blended with the one before it, and the resolution drops only on a device that can't keep up. Telling that apart from a browser that caps the frame rate takes a test: draw a quarter of the pixels for a moment and see whether the frames get any faster. When it is still, up to twenty jittered samples are averaged for smooth edges. The grain in the color is noise tied to each point's place in its original drop, so it stretches with the ink. The sheet is a mesh bent around a cylinder at the line where it leaves the water, and the print comes out as the tray's mirror image, as it does on real paper.

## Notes

- Real ink spreads, cracks and sinks, and none of that is simulated. The ink here only moves. The light on the water, the grain and the paper texture are painted in.
- The names follow tradition: stone is *battal*, come and go is *gel-git*, and ink rings are the Japanese *suminagashi*. *Ebru*, the Turkish word for marbling, is usually traced to the Persian for cloud, hence the title.
- Marbled sheets are hard to copy, so they were once used on money: the Bank of England adopted marbling as a security device in 1695, and the Continental Congress's twenty-dollar bills of May 1775 have a hand-marbled margin ([Benson](https://research.manchester.ac.uk/en/publications/curious-colors-of-currency-security-marbling-on-financial-instrum/)).
- The mathematics is set out in Jaffer's [Mathematics of Marbling](https://people.csail.mit.edu/jaffer/Marbling/Mathematics) and in Lu, Jaffer, Jin, Zhao and Mao, "Mathematical Marbling", IEEE Computer Graphics and Applications, 2012.
- Sheets are saved in your browser only. The sound is off until you turn it on. It needs WebGL 2 and loads two fonts from Google Fonts.
