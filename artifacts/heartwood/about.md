---
title: "Heartwood"
summary: "Plant your state's own tree in the year you were born, grow it through that state's real weather, then cut it open and write your life on its rings."
shelf: simulations
tags: [trees, dendrochronology, climate-data, space-colonization, webgl, plants]
made: 2026-12-25
updated: 2026-12-28
status: published
stage: tall
featured: true
autorun: true
capture_wait: 25000
---

A tree in a meadow, grown one year at a time from a seed. Pick a year back to 1895 and a US state, and the page plants that state's official tree: a redwood for California, a sugar maple for Vermont, a palm for Florida. It lives through the rain and heat recorded there, up to today. Then take a core or saw it down. Every ring is one year, wide when the rain was good and narrow in a drought, and each one can carry a note about what happened in it.

## How to use it

- **Plant it.** Set the year with − and +, or type one, and choose a state from **Tree and weather of**. **Lower 48** grows a white oak in the average weather of the contiguous states.
- **Oak instead** plants an oak in the weather of the state you chose.
- **While it grows,** drag to walk round the tree and pinch or scroll to come closer. **Pause** holds the season. **Skip to now** runs straight to today.
- Tap the grass to plant another beside it, up to four trees in all. They compete for the light.
- **Prune,** then swipe across a branch to cut it off. **Carve** cuts up to 14 characters into the bark, once the trunk is thick enough. The letters stay at the same height and widen with the trunk, except on a palm.
- **Take a core** pulls out a thin strip of rings and leaves the tree standing. **Put it back** and **Grow on** carry on past today, in ordinary years, until you press **Stop here**. **Saw it** fells the tree and shows the stump.
- **Tap a ring,** on the strip or the stump, for its width and that year's rain. Type in the box to pin a note to it. The left and right arrow keys step along the strip.
- **Picture** opens an image of the tree, or of the stump with its notes, to save.

## How it works

**The tree.** There are 34 kinds, each with its own leaves, bark, wood color and seasons. Leaves cast shade down through a grid of 1.6 million cells, 32 cm across for an oak and larger or smaller for other kinds. Every living bud reads the light in its own cell. Most broad-leaved kinds follow the self-organizing growth model of Palubicki and others: the light is added up on the way down to the root and shared back out as vigour, a little more to the leading shoot than to the side one at each fork (the Borchert–Honda rule). Buds with enough vigour grow, bending toward the brightest gap. A side branch that catches too little light for its size dies and drops. In conifers and a few others one leader climbs, and each branch below it reaches as far as its light allows. How tall a kind gets, how fast (a Chapman–Richards curve) and the outline it keeps to are set from published figures.

**The wood** follows Pressler's law: the area of new wood at any height is proportional to the leaves above it. That makes the trunk taper and the branches at a fork add up to the limb below. The ring area is then multiplied by how good the year was, and a big tree keeps back a smaller share for wood. A palm is the exception. It builds its trunk to full width first and then climbs from one bud, so it has no rings at all.

**The weather** is a table of yearly rain and temperature for 48 states, Alaska, Hawaii and the lower 48 as a whole, 1895 to 2025, packed into 28 KB. Alaska's records start in 1925 and Hawaii's in 1991; earlier years there count as average. A year's score comes from its rain, the previous year's rain and its temperature, each measured against the 41 years around it. The weights were fitted to published tree-ring measurements.

**The drawing** is WebGL2. Trunk and limbs are tubes with procedural bark, leaves are sprigs that cast real shadows on each other and the grass, and the felled tree swings down as a rigid rod hinged at the cut. The rings are drawn in the shader from the edge of every ring at 256 angles, with pores in the early wood and pale rays running outward.

## Notes

- Run on Colorado's weather, the ring formula follows measured Douglas fir rings from Mesa Verde with a correlation of 0.55 over 68 years. New Mexico gives 0.55 over 74 years and Arizona 0.35 over 95. These are the same trees the weights were fitted to. In the mountains of Washington it fails, because growth there depends more on cold.
- An oak planted in 1895 reaches 69 to 105 feet by 2026, depending on the state, with a trunk 29 to 33 inches thick. Over the same years New Mexico's piñon pine reaches about 22 feet and California's redwood about 207.
- Where a state's law only says "pine" or "oak", or names two trees, the page says which one it picked. Nevada's piñon is drawn like New Mexico's, though it is a separate species.
- For some kinds, among them cottonwood, birch, magnolia, holly, kukui and palo verde, there was no published height by age to be found, so theirs is an estimate.
- Simplified: one figure per state per year is rough, and a formula from dry-country conifers has been lent to every kind and softened for wet states. There are no storms, insects, diseases or fires, and branches do not sag. Every tree is allowed to live to today, though few redbuds see 75.
- Notes on rings last until the page is closed or another tree is planted. **Picture** is the way to keep them.
- Needs WebGL2 with floating-point render targets. With reduced motion set, the camera moves less and the seasons hold at midsummer while the tree grows.
- Weather: NOAA NCEI nClimDiv, public domain, from DataHub's tidied copy. Tree rings for fitting: the sample sets in the dplR package for R. State trees: the US National Arboretum's list, compared with Wikipedia's and netstate.com's. Heights, thickness and ages: mostly *Silvics of North America*, US Forest Service.
- Typeface: National Park, embedded under the SIL Open Font License.
