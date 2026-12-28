---
title: WebGPU Storm Clouds
summary: "A storm sky ray-marched live in WebGPU: sunlit cumulus on one side, forked lightning under a dark cloud on the other, and every shader open to read."
shelf: generative-art
author: "Anriku | https://anriku.com"
tags: [webgpu, wgsl, volumetric-clouds, ray-marching, lightning, weather]
made: 2026-12-15
updated: 2026-12-22
status: published
featured: false
autorun: false
capture_wait: 2500
links: ["Source on GitHub | https://github.com/anriku-ventures/webgpu-storm-clouds"]
---

White cumulus drifts on the left of the sky and a dark storm cloud hangs on the right, with a bolt of lightning striking below it about every twelve seconds. Both clouds are 3D volumes that your graphics card builds when the page opens and then lights in real time. The page times your GPU before it starts, and shows a still painting of the same sky if the live one would run too slowly.

**The lightning flashes.** Leave this one closed if flashing light is a problem for you. If your system is set to reduce motion, you get the painting instead.

## How to use it

- Press **Run** and wait for the check. The **Quiet** and **Lightning** readings are your GPU's average time per frame in calm weather and during a strike, and **Limit** is the 15 ms cutoff.
- Turn off **Speed check** to run the live sky even if your GPU misses the cutoff.
- **New sky** builds a different set of clouds. The pause button freezes the weather.
- While it runs, the corner shows frames per second, **Frame avg**, **Slowest** and **Queue wait**, the time the GPU takes to finish its queued work.
- Go fullscreen and leave the mouse alone for two seconds to hide the controls.
- **View WGSL** opens a reader with every shader the page uses. **Jump to source** moves between the files each one is assembled from, and you can copy or download the code. The reader works without WebGPU.

## How it works

Compute shaders fill two 3D density textures at startup, 544×264×456 voxels for the white clouds and 384×264×456 for the storm. Each begins as a set of ellipsoid lobes joined with smooth unions, and a second pass erodes them with fractal value, gradient and Worley noise. A random seed varies the lobes, so each load gives a different sky.

To shade a pixel, a fragment shader marches a ray through the volume from front to back. At each sample it takes a second, shorter march toward the sun to find how much light arrives, using Beer-Lambert absorption, Henyey-Greenstein phase functions and an approximation of multiple scattering. The sky behind is a separate scattering shader drawn at half resolution, and an ACES curve converts the combined HDR layers for the screen.

That march is the expensive part, and clouds change slowly, so the view is split into six vertical strips and only one is redrawn per frame. Each fresh strip is blended into a running history at 20%, which also averages out the grain from jittered ray starts. A lightning bolt would be over before all six strips came round, so it is drawn separately on every frame: a main channel and three branches, sphere-traced from distance functions, with the flash added to the clouds when the layers are combined.

The speed check renders real frames at two moments, calm weather and 2.413 seconds in, when the bolt strikes for a second time. Each gets two warm-up frames and five timed ones. If either average is over 15 ms, the page shows the painting.

## Notes

- Sent in through [issue #22](https://github.com/dogum/artifact-shelf/issues/22). This is `clouds.html` from release v1.0.3, unchanged. The clouds were made for the Anriku homepage.
- The live sky needs a browser with WebGPU and a real graphics card. The painting is a JPEG XL image, so a browser with neither WebGPU nor JPEG XL shows a plain blue gradient.
- The code is under the MIT License, copyright 2026 Anriku Ventures OÜ. The wordmark font is Anriku Sans Wordmark, a modified subset of Roboto 3.016 ExtraBold (copyright 2011 The Roboto Project Authors), under the SIL Open Font License 1.1. The full license texts are inside the HTML file.
- The poster is the lightning painting embedded in the file, not a capture of the live sky.
