---
title: After infinity
summary: Everyone ever born, one point of light per million people, turned through four dimensions until history closes into rings and you pass through infinity.
shelf: explainers
tags: [four-dimensions, hopf-fibration, world-population, singularity, particles, webgl]
made: 2026-12-29
status: published
featured: true
autorun: true
capture_time: "2026-12-29T17:00:00Z"
capture_motion: reduce
capture_wait: 3000
---

In 1960 Heinz von Foerster, Patricia Mora and Lawrence Amiot fitted a curve to two thousand years of world population and found that it reached infinity on Friday 13 November 2026. This piece starts from the fact that the Friday has passed, and counts the days since. About 117,600 points stand for everyone ever born, a million people each, and every point has a place on Earth and a date, which makes the whole cloud a four-dimensional object you can turn.

## How to use it

- It opens with a choice: **Begin** starts the sound, **Begin without sound** doesn't. **Sound on** / **Sound off** at the top switches it later.
- **Next** and **Back** step through twelve scenes, from one point to the page on the other side. The **←** and **→** keys do the same once the piece has focus.
- **Drag** the picture to look around it. **Pinch** or **scroll** to zoom.
- From the fourth scene on, most scenes have a dial under the words that turns the fourth dimension. In the history scenes it swings time into view and out again, so the column of dates folds back into a globe with older globes inside it. In the ring scenes it turns the rings through infinity.
- **Go through** crosses over, and the dark page turns white.
- The last scene is free to explore: **Globe**, **Nested**, **History**, **Curve** and **Rings**, a button for either side of infinity, and a slider that lights up the year you were born in every view.
- **What's real here** lists which parts are exact, which are estimates and where the numbers come from.

## How it works

Each point is a position on a sphere plus a time, so it lives in S² × ℝ. One 4×4 matrix, built from rotations in the xz, yw, zw and yz planes, turns the cloud, and a single projective step takes it from four dimensions to the screen. Seen from the front, the past is further away along the fourth axis, so it appears as smaller Earths inside the present one, the way a drawing of a tesseract shows a small cube inside a large one. A 90° turn in the yw plane lays time out from bottom to top.

The rings are the Hopf fibration. Each place on Earth is sent to a great circle on the 3-sphere, and each person's position in birth order becomes an angle around that circle. Moving the four-dimensional camera to the pole of the sphere makes the same projection stereographic, which is why any two rings are linked exactly once, and why infinity is an ordinary point that the rotation carries people through.

The dates are sampled from the Population Reference Bureau's table of births since 190,000 BCE, with UN yearly totals after 1950, on a time axis that is logarithmic in years before now. The curve view sets the area of each slice to the population alive at that time and draws the 1960 equation, 179 billion ÷ (2026.87 − year)<sup>0.99</sup>, beside it. The places are drawn at random around about a hundred hand-placed centres, weighted by era and kept on land by a one-degree mask.

It is drawn in WebGL2 with no library. Points and lines add up in a half-float buffer, followed by a six-level blur for the glow. Past infinity the same buffer is read as ink: the page color is multiplied by the exponential of minus the density, so overlapping points darken the paper. The sound is Web Audio: a soft pad that cross-fades to a new chord with each scene, all in C major, a few rounded notes over it that climb in steps while the curve does, and one quiet note for some of the births in the closing scene.

## Notes

- The 1960 fit gave 2026.87, give or take about five and a half years. The exact Friday was partly a joke, since 13 November was von Foerster's birthday. The paper is [Science 132, 1291–1295](https://doi.org/10.1126/science.132.3436.1291).
- The early figures are the least certain. PRB calls its method semi-scientific, and other estimates of everyone ever born are much lower. The places are a sketch from general history, so read the continents and not the single dots.
- The count of people born since you opened the page runs at a fixed 4.2 a second, from the UN's figure of about 132 million births a year.
- There is no agreed test for whether a technological singularity has happened, and the piece doesn't claim one. That machines could restart the loop between people and ideas is presented as an open question.
- With reduced motion set in your system, the drifting stops, scenes change at once and the crossing has no white-out.
- This copy makes two small changes for phones: when the words change it says so, so that the Artifact Shelf label moves out of their way, and short screens leave the 50,000 BCE mark off the time axis to make room.
- It needs WebGL 2, and loads two fonts from Google Fonts. Nothing else leaves the page.
