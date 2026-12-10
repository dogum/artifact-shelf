---
title: Event Horizon
summary: A black hole that writes its own music. A synth compiled to WebAssembly plays chords and a heartbeat, and a quarter of a million particles move to it.
shelf: generative-art
tags: [black-hole, generative-music, webassembly, particles, gravitational-lensing, three-js]
made: 2026-11-24
status: published
autorun: true
capture_click: "#quietBtn"
capture_wait: 4000
---

A black hole with a disk of glowing particles around it, and a piece of music that never repeats. The music is written as it plays: a Markov chain picks the chords, Euclidean rhythms set the arpeggios, and a two-beat heartbeat runs under it. Every note pushes the particles, and the photon ring around the shadow is the live sound spectrum.

## How to use it

- It opens with a choice: **Begin with sound** or **Watch silently**. Headphones help. **Sound off** in the corner (or **M**) switches it either way later.
- **Drag** to orbit and **scroll** or **pinch** to zoom.
- **Tap** to strike a note where you tap; higher notes sit further right. **Hold** to open a gravity well that pulls the particles in, and **let go** to burst them outward. **Space** strikes a chord.
- The keys **A** to **L** play notes, and each sends a ripple through the disk.
- The five scenes are **Accretion**, **Nebula**, **Armillary**, **Knot** and **Words**, on the buttons or the keys **1** to **5**. **Auto** moves to the next scene every 30 seconds until you touch something.
- Type into **Write in light…** and press Enter, and the particles spell your words (up to 24 characters).
- **How it works** opens the page's own notes.

## How it works

The sound comes from a 15 KB WebAssembly module compiled from C, with no C library and no samples, embedded in the page as base64. It runs in an AudioWorklet and renders every sample: FM voices, the chord chain, the arpeggios, the heartbeat, a ping-pong delay and a Freeverb reverb. Before you turn sound on, the same module runs silently on the main thread so the picture still follows the music. The worklet timestamps each note, and the visuals hold it until `getOutputTimestamp()` says it is reaching your ears, so the flashes land on the beat.

The particles are a GPU simulation in three.js: 262,144 on a desktop (65,536 on phones), with position and velocity stored in float textures and stepped by fragment shaders each frame. The forces are orbital steering around the hole, curl noise, springs toward the shape of the current scene, shockwaves from notes and taps, and the gravity well. The Words scene draws your text into a canvas and turns it into spring targets.

The lensing is an approximation done on the screen. Particles behind the hole's depth are drawn to their own target and bent with the point-lens equation β = θ − θ<sub>E</sub>²/θ, with one Einstein radius for the disk and another for the distant stars, which lifts the far side of the disk over the shadow. The side of the disk coming toward you is brightened for Doppler beaming. The image goes through half-float targets, a 13-tap downsample and tent-upsample bloom, ACES tone mapping and a little colour fringing.

## Notes

- It needs WebGL 2; without it the page says so. It loads three.js 0.149 from jsDelivr and fonts from Google Fonts, and makes no other requests.
- With reduced motion set in your system, the camera drifts much more slowly.
- This copy fixes three things in the original. After **Watch silently** the sound had not been set up, so **M** did nothing; it now does what the **Sound off** button does, starting the sound the first time. Between about 640 and 1,060 pixels wide the scene buttons ran under the text box and the Auto and Sound buttons, which caught their clicks; the scenes now sit on their own row there. And with sound on in a background tab, the notes waiting for the picture piled up without limit and all played back at once on return; the backlog now keeps only the latest 400.
- Pocket Black Hole, on the Simulations shelf, traces the light around a black hole properly, ray by ray. This piece takes the faster screen-space shortcut so the particles and music can run alongside it.
