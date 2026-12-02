---
title: Orbital Data Center
summary: Eighty-one one-rack GPU satellites flying as one data center 1,000 km up, followed from Starship's bay to the cluster in a 3D drawing you can turn.
shelf: explainers
tags: [webgl, isometric, spacecraft, starship, data-centers, thermal]
made: 2026-10-21
updated: 2026-12-01
status: published
featured: false
autorun: true
capture_wait: 3000
capture_click: "[data-poster]"
capture_motion: reduce
---

A data center in orbit as it might fly from about 2028: 81 satellites, each carrying one Nvidia Kyber Galaxy-class rack of 72 GPUs in a 2.29 t spacecraft, flying in formation 1,000 km up in a dawn-dusk orbit, inside the shells the FCC licensed for SpaceX's Starmind constellation. The page follows one satellite from Starship's payload bay, through its unfolding and its climb, to its place in the cluster, then opens it up. Two findings shape the sequence: 30 flat-packed satellites fill the bay at 69 t, well under Starship's mass limit, and the droplet-sheet radiators start only once the climb is over.

## How to use it

- In Fig 1, press Play or pick a step: In the bay, Release, Unfold, Climb, Droplet sheets, Cluster. The slider scrubs the whole sequence. Pause stops all motion, the cluster's turn included, and the 0.5×, 1× and 2× buttons set the speed.
- Drag the drawing to turn it. Pinch, hold ⌘ or Ctrl while scrolling, or use the − and + buttons to zoom. Double-click to go back to the step's own view. The arrow keys step through, and Space plays or pauses.
- Point at any part to read what it is. In the cluster, it also says which of the 81 satellites it belongs to.
- Fig 2 shows the formation seen square to the Sun over one orbit, each satellite drawn to scale. Drag the slider to stop it at any point and read the distance between neighbours.
- Fig 3 is the satellite cut open: hover to lift the lid and pick a part, use the numbered buttons to pick an assembly, the 0.8×, 1.0× and 1.2× buttons to set the GPU clock, and Thermal (or T) for a false-colour view from 260 K to 360 K.

## How it works

Fig 1 is drawn by a small hand-written WebGL2 renderer that copies the Anatomy kit's drawing style in 3D. The camera is orthographic, so the picture stays an isometric drawing at any angle. Each part is shaded between five tones of paper by how it faces a light that turns with the camera. A second pass draws ink outlines wherever the part under a pixel changes, the depth jumps or the surface turns sharply, read from a buffer of part ids, normals and depth. Thin detail lines (array cells, panel seams, the droplet streams) are drawn on top and tested against depth. The same id buffer answers what the pointer is over.

Every part of the satellite is built in the browser in metres from one shared geometry file, and every part that moves while it unfolds has a pose for any point in the sequence. Three arms at each end of the bus swing the roots of the array strips out, then each strip rolls out on two booms with its drum travelling outward. The sheet frames unfold along the radial direction, the generator bars rise on their masts, and the droplet streams scroll down from generator to collector. The deployed satellite is merged into one mesh and drawn 81 times with instancing for the cluster.

The numbers come from the satellite's sizing model, re-run inside the licensed shells and checked against SpaceX's published AI1 satellite, and extended here for launch, climb and formation. The packed satellite is a 5.3 by 5.6 m slab 0.73 m thick, so the 22 m bay holds 30 (69 t), where Starship's mass limit would allow 43. The climb from 270 km to 1,000 km costs the difference of the two orbital speeds, 393 m/s, which one Starlink-class argon Hall thruster supplies in about 60 days for 36 kg of argon. Face-on at 270 km the array would take about 4.5 N of drag against 0.17 N of thrust, so it climbs edge-on, which a dawn-dusk orbit gives for free. The formation is a solution of Hill's equations: every satellite rides a 2:1 ellipse about the cluster's centre once an orbit, so the grid turns as one, and the distance between neighbours swings between 200 and 400 m.

Fig 3 is an isometric cutaway built in Node with the Anatomy kit, with every overlapping pair of parts ray-cast to set the painter's order and an audit that checks nothing passes through anything and every part rests on another. The droplet sheets are a WebGL layer on the plane x = 0, and their thermal colour follows the oil from the generator down to the collector.

## Notes

- The rack, Kyber Galaxy, is Nvidia's: 72 Rubin GPUs and 36 Vera CPUs, a third the size of the ground system, cableless, with liquid loops and deployable radiators (Nvidia, 1 December 2026). Its mass, about 0.5 t, and its first flight in 2027 are Ian Buck's figures as reported by Constellation Research. The rack's shape is not published; the page lays a 0.5 m³ rack flat, 0.4 m tall.
- AI1, as SpaceX published it: 175 kW average and 250 kW peak, a 210 kW array, a 160 m² liquid radiator, 75 m wingspan, sun-synchronous orbit. The same model sizes 159 m² for it, which works only with a radiator near 91 °C. This design keeps stock chips and a 57 °C droplet sheet of 335 m² instead.
- The FCC licence of 25 November 2026 allows up to a million satellites in 50 km shells between 500 and 1,002 km. The model's best design flies at 1,000 km, where eclipses last at most 13 minutes and happen on 56 days a year; the GPUs throttle through them.
- Droplet-sheet radiators have been studied since the 1980s but not flown at this size. The model counts 0.6 kg/m² for the sheet and 0.02 kg/m² a year of oil lost to evaporation.
- The clamshell nose and the dispenser rails are illustration. SpaceX has published neither a door nor a dispenser for payloads like these; Starlink satellites leave through a slot in the side. The payload bay is drawn as a plain cylinder 8 m across and 22 m tall, the extended volume in SpaceX's 2020 Starship payload guide.
- The cluster's 81 satellites follow Google's Project Suncatcher study, which plans 81 satellites within a kilometre at 100 to 200 m spacing. These wings span 90 m, so the spacing here is doubled.
- Drag at 270 km uses an air density of 5 × 10⁻¹¹ kg/m³. The real value swings several times over with solar activity.
- Version 2 (December 2026) replaces the first version's 1.15 MW, 15.9 t node at 1,400 km, which sat outside the licensed shells, with the one-rack satellite the re-run model chose.
- The satellite cutaway is built with [Anatomy](https://github.com/wheresryan22/anatomy) (MIT), an agent skill for isometric figures. The 3D renderer follows its drawing rules.
