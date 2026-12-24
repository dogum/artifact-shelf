---
title: "One Long Yarn"
summary: "A page knitted from a single thread, simulated loop by loop. Pull the loose end to unravel the words on to a ball, then knit the next page from it."
shelf: simulations
tags: [knitting, yarn, cloth-simulation, position-based-dynamics, textiles, webgl]
made: 2026-12-24
status: published
stage: tall
featured: true
autorun: true
capture_wait: 6000
---

A piece of knitting on a dark table, with words knitted into it and one loose end. Pull the end and the page unravels stitch by stitch on to a ball, letters and all, and the same yarn then knits itself into the next page. Every loop is simulated, so the cloth stretches, snags and ladders the way a jumper does. On the last page it knits whatever you type.

## How to use it

- **Hold the loose end**, or the ball, and pull. The longer you hold, the faster it runs. From the keyboard, hold **P**.
- **Knit the next page** draws the rest of the yarn on to the ball and knits it up again. Press it a second time to hurry. **Back** goes to the page before.
- The tools appear as the pages need them:
  - **Tug** drags the cloth. Two fingers can pull it two ways at once.
  - **Snag** catches one loop and pulls it out. Its neighbours tighten to pay for it. Tug the cloth beside a snag to work it back in.
  - **Drop** slips the bottom stitch off a column, and a ladder runs up to where you touched.
  - **Mend** hooks the fallen loops back up as you drag down the ladder.
- On the last page, type something and press **Knit it**. Long messages are broken into lines that fit.
- **Sound** adds the soft knock of each stitch. It is off until you ask for it.

## How it works

The cloth is plain stocking stitch, about 4,200 loops on a phone and 3,500 larger ones on a wide screen. The moving parts are the crossings, two to a stitch, where one loop passes through the one before it. Between crossings run four lengths of yarn per loop: two legs, the head, and the link to the next stitch. Each frame the crossings are moved until every length agrees with its ends, by position-based dynamics, with limits that keep neighbouring loops from passing through each other and a little stiffness against folding.

The yarn hardly stretches. What gives is its share-out: where one side of a crossing is tighter than the other by more than friction can hold, yarn slips through. Cloth lying still grips its yarn and cloth on the move lets it slip. The rest follows from that. A sideways pull turns legs into arcs, so the cloth widens and shortens. A snag drains the stitches beside it, the nearest ones most. A dropped loop frees the one above it, and pulling the cloth sideways draws the rungs of the ladder straight.

Everything is drawn as one list of points in the order it was knitted, some 40,000 of them, held in a texture. The graphics card threads a Catmull–Rom curve through them and skins it as a three-ply strand with fibres, a shadow map and darkening where the yarn is buried. The ball is wound from the same list, its size set by the length of yarn on it, and its outer layers carry the colours of the stitches that were unravelled last.

## Notes

- Pulled across, the simulated cloth goes past two and a half times its width. Pulled along, it locks well before twice its length. Yarn is neither made nor lost while the cloth is pulled about.
- Set by eye: the spring in the yarn, the friction, and the speed at which a ladder runs. The cloth has not been compared with a measured one.
- The thread is dyed again for each page, a stitch at a time, so that the colours fall into words. A knitter would carry two yarns and swap between them. A loop pulled out in a snag keeps the colour of its own stitch.
- Only neighbouring loops can touch, so the cloth can pass through itself if it is folded over.
- D. L. Munden showed in 1959 that the size of plain knitting at rest depends on the length of yarn in each stitch. Treating the crossings as the moving parts follows Cirio, Lopez-Moreno and Otaduy (2015), after the yarn-level simulations of Kaldor, James and Marschner (2008). The method here is a much simpler one.
- Needs WebGL2. With reduced motion set, pages change at once instead of unravelling.
- Typeface: Besley, embedded under the SIL Open Font License. The letters in the cloth were charted for this piece.
