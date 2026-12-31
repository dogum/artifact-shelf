---
title: Fortrench
summary: An operating system in Fortran with a 3D racer, a small GPT that writes like Shakespeare and a short film. Its real kernel boots on a PC inside the page.
shelf: computers
tags: [fortran, operating-system, wasm, software-rendering, transformer, ocean]
made: 2026-12-29
updated: 2026-12-31
status: published
featured: true
stage: tall
autorun: false
capture_poster: own
---

A window onto the deep sea, with a submarine idling past and three portholes along the bottom, one for each program. Fortran works out every pixel and every note. The same source compiles two ways: for the browser, and into a 589 KB kernel that boots an empty PC with nothing else on it. The page can run either.

## How to use it

- **Power on** starts it. It makes its own sound, so turn that up.
- **Racer** is a tunnel you ride round the inside of. Drag left and right, or use the arrow keys. Dodge the coral and collect the lights: a full gauge sets off a surge that smashes through barriers. Three hits and you are crushed.
- **Bard** writes one letter at a time and shows its five best guesses for the next. The letters that glow are the ones it is looking back at. **Romeo**, **Juliet** and **Richard** choose who speaks, and the slider runs from **Calm** to **Wild**.
- **Learn**, in Bard, starts a new network from random numbers and trains it on part of Romeo and Juliet while you watch. It prints a line of what it can write every few seconds.
- **Film** plays "Descent", 80 seconds from the surface to a station on the sea floor. The left and right arrow keys skip five seconds.
- **Boot the kernel**, further down the page, swaps the browser build for the real one on an emulated PC. The same button takes you back.
- **Home** or `Esc` leaves a program, and `1` to `3` open them. Every source file is at the bottom of the page.

## How it works

The kernel has no C and no assembly files. A boot loader looks for a signature in the first bytes of a program, and here that signature is a Fortran array. The few processor instructions Fortran has no word for, such as sending a byte to a port or loading the interrupt table, are stored as numbers in other arrays and called by pointing a procedure pointer at them. From there it sets up memory segments and interrupts, times the processor against the PC's timer chip, finds the graphics card on the PCI bus and drives a Sound Blaster 16 through its DMA channel. Touches arrive over the serial port in five-byte packets.

Nothing is drawn by a graphics chip. Water, sunbeams and glows are worked out on a coarse 80 by 120 grid of light, then enlarged with interpolation and ordered dithering. Gouraud-shaded triangles, antialiased lines and additive glows go on top. The trench in the film is a height field drawn column by column, and its music comes from wavetable voices with a stereo echo, written into a ring of memory the sound card reads.

Bard is a character-level transformer: three layers, six attention heads and 353,280 weights, trained for 38 minutes on two processor cores by the same `gpt.f90` that runs in the page. The file has the attention, the backpropagation and the Adam optimiser written out by hand, checked against measured slopes, and its own `exp` and `log`. The weights are stored at 8 bits each. The newborn network in **Learn** has 17,408 weights and one layer.

For the browser, LLVM's Fortran compiler produces its 32-bit intermediate form, which is handed to LLVM's WebAssembly back end. One file changes between the two builds. In place of ports and interrupts it asks the page for the time, the sound position and what your finger is doing.

## Notes

- The browser build draws 640 by 960 pixels at up to 60 frames a second. The kernel draws 320 by 480, and in the emulator it runs at about 30 on a recent computer.
- The kernel has been tested in QEMU and v86 only. It uses the graphics adapter those emulators provide, so it won't show a picture on a physical PC.
- The emulated PC is [v86](https://github.com/copy/v86) by Fabian Hemmer and contributors (BSD 2-Clause), with the [SeaBIOS](https://www.seabios.org) firmware (LGPL version 3). Those parts and the page itself are not Fortran. The lettering is IBM Plex, under the SIL Open Font License.
- Bard writes nonsense in the right style. It learned from public-domain Shakespeare, one letter at a time, and has no idea what it is saying.
- The source is in this repository's [workshop](https://github.com/dogum/artifact-shelf/tree/main/workshop/fortrench), with the trainer and the build.
