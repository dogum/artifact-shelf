---
title: "Fifteen Teeth"
summary: "A hand-cranked music box you can play: punch a tune or your name into its paper strip, and hear it change with whatever the box stands on."
shelf: simulations
tags: [music, sound, acoustics, webgl, web-audio, paper]
made: 2026-12-26
status: published
stage: tall
featured: true
autorun: true
capture_wait: 25000
---

A paper-strip music box on a table in the morning sun. Turn the red handle and the strip runs through, each hole lets a small wheel lift one of fifteen steel teeth, and the tooth rings. The sound is worked out from the shape of the teeth and of the thing the box is standing on, so moving it from the table to a biscuit tin changes the music.

## How to use it

- **Turn the red handle** clockwise by dragging it round. The music goes as fast as you do. **Turn it for me** keeps a steady hand on it.
- **Drag the box** by its body and set it down on the tin, the book or the cigar box, or tap one of them to send it there. In the air it is a whisper.
- **Punch** lays the strip flat. Tap to make a hole and tap a hole to tape it over. Drag to slide along, pinch to zoom, **Undo** steps back and **Longer** adds paper.
- **Paper** has five tunes, a blank strip, and **Your words**, which punches up to 18 letters as holes. **Turn it over** and **Last note first** play a strip upside down or backward.
- **Join the ends** makes a loop. **Join with a twist** makes a Möbius strip, which plays the tune upside down every second time round.
- **Closer** moves in on the wheels and shows the teeth shaking 170 times slower than they do.
- **Picture** opens an image to save. **Copy a link** puts the whole strip in a web address.
- On a keyboard, space starts and stops it. While punching, the arrow keys move the mark and Enter punches.

## How it works

**The teeth** are steel cantilevers, 23.6 mm long at the low end and 14.4 mm at the high end, with lead under the lowest seven. Each is cut into 14 beam elements (Euler–Bernoulli, with Hermite shapes) and its first five modes come from the eigenvalue problem. Tuning works the way a comb maker does it: a hollow near the root is deepened until the pitch is right, from 523 Hz to 2,093 Hz. The second mode lies about seven to eight times higher and gives each note its bright start.

**What it stands on** is a plate with its own size, thickness, stiffness and loss. The page adds up the plate's bending modes at each of 4,096 frequencies, with the movement as a lump of metal between the teeth and the plate, and works out the pressure half a meter away in seven directions, five of them arriving late as if off the walls. An inverse Fourier transform turns that into an impulse response, and the Web Audio convolver plays the teeth through it. No recordings are used.

**The paper** is a ribbon of card 41 mm wide, followed at both edges every 6 mm and stepped 540 times a second. Bending is solved for the whole strip at once as a banded linear system, and so is its length, so it can droop, drape over the boxes and stand up as a loop.

**The picture** is WebGL2 with one sun. The paper has its own shadow map, so light comes through the holes and lands on the table, sharper the closer the paper is.

## Notes

- Computed at half a meter, one tooth averages 59 dB in the hand, 76 on the table, 84 on the cigar box, 66 on the tin and 63 on the book. The page draws those differences in by about a quarter, and evens out differences between notes by about three quarters, so that a phone can play the quiet ones.
- Louder is also shorter. On the cigar box the low G fades in half a second. On the table it takes about two.
- Holes in one row must be 8 mm apart to sound, because that is the distance between the points on a wheel. This is a limit of real paper-strip movements too.
- Checked against the bending curve of a heavy strip: with 12 cm hanging free, the simulated paper droops 1.3 cm where theory gives 1.0.
- Simplified: the tin and the cigar box are lids only, with no air inside. The push is at one spot. The paper can pass through itself.
- Both Ways was written for this page so that it works either way up. The other four tunes are traditional or long out of copyright. Vi Hart has a well-known video of a Möbius strip in a real music box.
- Needs WebGL2 with floating-point render targets. There is no sound until you touch it.
- Typeface: Averia Serif Libre, embedded under the SIL Open Font License.
