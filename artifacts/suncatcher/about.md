---
title: "Suncatcher"
summary: "A clear pane of glass, shaped so that sunlight passing through it lands as words. Push it, cut it, or type your own message for the sun to write."
shelf: simulations
tags: [caustics, refraction, optics, inverse-design, light, webgl]
made: 2026-12-24
status: published
stage: tall
featured: true
autorun: true
capture_click: "#cm"
capture_wait: 6000
---

A pane of clear glass hangs on a red cord in front of a sunlit wall. Nothing is printed on it. One face has shallow hills and hollows, and they bend the sunlight so that it lands on the wall as words, or as the moon, or as whatever you type.

## How to use it

- **Drag the glass** away from the wall, or use the **From the wall** slider. The light gathers into letters at about 40 cm and folds over itself beyond that. Tap the distance to go straight to 40 cm.
- **Push the glass** by dragging it sideways and letting go, or press **P**. The light swims, then settles back into the words.
- **Rays**, or **R**, draws threads from the glass to the wall. Each one carries the same amount of light.
- **Next**, or **N**, moves on. On the third page, draw on the wall and the glass changes shape to send light there.
- On the fourth, drag a line across the glass to cut it. Press **Cut** to put the cutter down and push the pieces, and **Mend** to join them again.
- On the last page, type a message of up to 48 characters. **Copy link** makes a link that opens with your words in the light.

## How it works

The page works backwards from the picture to the glass. It divides the pane into 49,152 squares and follows sunlight through each one with Snell's law, into the front face and out of the back. Where a square's light is spread too thinly on the wall for the picture, that part of the glass has to gather more, and where it is packed too tightly it has to gather less. The corrections go into a Poisson equation, solved with a multigrid method, which gives a small change to the height of the glass everywhere. Then the light is traced again. Up to eighty rounds bring it to the picture. This amounts to solving a Monge-Ampère equation, the one behind optimal transport, which asks how to move light from an even spread into a given picture.

The wall is drawn by carrying every square of glass to where its light lands and making it as bright as it has been squeezed. Folds add up by themselves, which is where the bright curves come from when the glass swings. The sun is half a degree wide, so the result is blurred by a disc that grows with the distance to the wall.

A cut pane is a set of convex pieces, each on its own cord and swinging on its own spring. The light of each piece is carried by that piece, so when they hang straight again the words line up.

## Notes

- Three of the finished panes, at two angles of the sun, were checked with a separate program that sent ten million rays through each as a solid with its real height. The pictures matched the page's own (correlation 0.99 or better).
- The panes are 24 by 18 cm. The front rises and falls by 7 to 15 mm in those three, with slopes of less than ten degrees. Nobody has made one.
- Left out: the spread of colours, which would move blue from red by two thirds of a millimetre at most, against a blur of four millimetres from the sun; light that bounces about inside the glass; and light that passes through two pieces.
- Set by eye: how the glass swings, how the pieces knock together, and the reflections in the glass. Real glass does not change shape between pages.
- Bronze "magic mirrors" from China and Japan throw a picture with reflected sunlight. Michael Berry explained the picture from the faint relief of the mirror in 2006, and proposed clear "magic windows" in 2017. Schwartzburg, Testuz, Tagliasacchi and Pauly published a method for high-contrast pictures, based on optimal transport, in 2014. The method here is a simpler one with the same aim.
- The moon is painted by hand from the positions of its seas and larger craters.
- Around Christmas the last page starts with a seasonal message.
- Needs WebGL2 with floating-point render targets. With reduced motion set, the glass doesn't swing.
- Typeface: Jost, by Owen Earl, embedded under the SIL Open Font License.
