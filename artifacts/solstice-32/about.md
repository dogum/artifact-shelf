---
title: Solstice 32
summary: A working computer on a desk on a snowy night. Write C on it, compile it to RISC-V, and whatever you put on the screen lights up the room.
shelf: computers
tags: [risc-v, emulator, compiler, path-tracing, webgl, retro-computing]
made: 2026-12-21
status: published
featured: true
autorun: false
capture_poster: own
---

An old computer on a desk by a window, with a lamp, coloured bulbs and snow falling outside. The computer works. It has a processor, a shell, a text editor and a C compiler, and its programs are C source files you can read, change and run. When a program draws a fire, the wall behind the desk flickers with it.

## How to use it

- Click the screen, or press **Lean in**, and type. **Sit back** returns you to the desk. The keys on the desk move as you press yours, and you can click them too.
- `help` lists what is on the disk. `fire`, `planet`, `maze`, `life`, `snake`, `tune`, `glow` and `morse` are programs, and `cam` shows the room as you are seeing it, computer included. `Esc` leaves a program.
- `edit fire.c` opens a program in the editor. `Ctrl S` saves it, and `Ctrl R` saves and runs it. `edit mine.c` starts one of your own. What you save stays in your browser.
- `cc fire.c` compiles, and `dis fire` then prints the machine code. `cat readme.txt` explains the rest.
- `lamp`, `lights` and `snow` set the room from the keyboard. Clicking the lamp, the bulbs, the window or the power button works as well.
- Drag to look around, and scroll or pinch to move closer. On a phone, tap the screen for the keyboard.

## How it works

The processor is a 32-bit RISC-V (RV32IM) interpreter in JavaScript, with 4 MB of memory for each process. The compiler is JavaScript too. It turns C into real RV32IM instructions: tokens with `#define`, a typed tree, then code with the busiest variables kept in registers. The shell is a C file on the disk and is compiled when the machine switches on. The library that every program links with is there to read as `libc.c`.

The room is lit by path tracing, done once in light-map space on the graphics card. Every point on every surface sends out 240 paths of up to three bounces through a bounding volume hierarchy, a slice at a time so the page stays responsive, and the noise that is left is smoothed only between neighbouring points on the same surface. The lamp, the screen, the window and the bulbs are traced as four separate groups. Light adds up, so any of them can change at any moment without tracing again, which is how a fire on the screen can light the wall as it burns.

Programs reach the room through a few calls. `room(LAMP, 0)` turns off the lamp, and `camera(buf)` hands a program the picture you are looking at. Sound is four synthesised voices for the computer, plus the wind outside and the click of the keys.

## Notes

- Everything is in one 203 KB file: no libraries, images, models, fonts or sound files. `cat self.html` prints all of it on the computer's own screen.
- It needs WebGL2 for the room. Without it, you get the computer's screen on its own, still working.
- The light takes a little while to settle after the page opens. The line under the title counts the paths.
- Left alone, it runs through its own programs until somebody types.
- `tune` plays Bach's Prelude in C major.
