# Fortrench

**An operating system in Fortran, with a 3D tunnel racer, a small GPT and a short film.**

It builds two ways from the same source. One is a kernel that boots an empty PC, with no C, no assembly files and no run-time library. The other is WebAssembly for the browser. The page built from this folder is [`artifacts/fortrench/index.html`](../../artifacts/fortrench/index.html), one HTML file with both builds inside, on the shelf at <https://dogum.github.io/artifact-shelf/a/fortrench/>.

## Build it

On Ubuntu 24.04 or similar, with Node 20 or later:

```sh
sudo apt install gfortran binutils flang-20 llvm-20 lld-20
```

From the root of the shelf, this builds the page, stamps it with a hash of this source and puts it on the shelf:

```sh
npm run workshop -- fortrench
```

From this folder, `sh build.sh` does only the build and leaves `dist/index.html`. The parts are `sh kernel.sh target/fortrench.elf` for the kernel, `sh browser/make.sh target/fortrench.wasm` for the browser, and `node page/pack.mjs target dist/index.html` to join them, which is all you need after changing nothing but the page.

## Boot it

```sh
qemu-system-i386 -kernel target/fortrench.elf -m 64 -vga std
```

Arrow keys steer, `1` to `3` open the programs and `Esc` goes home. For sound, add an `sb16` device with your system's audio, for example `-audiodev coreaudio,id=a -device sb16,audiodev=a` on a Mac. `python3 boot-test.py target/fortrench.elf` boots it unseen and checks that it gets as far as drawing.

It has been tested in QEMU and v86 only. It sets the screen up through the graphics adapter those emulators provide, so it won't show a picture on a physical PC.

## What's here

| | |
|---|---|
| `os/kernel.f90` | Where the processor arrives from the boot loader |
| `os/machine.f90` | The hardware: ports, memory segments, interrupts, timer, keyboard, serial touch, PCI, screen, Sound Blaster 16 |
| `os/libc.f90` | The handful of routines the compiler expects to exist |
| `os/station.f90` | Start-up, the home screen and switching between programs |
| `os/racer.f90`, `os/bard.f90`, `os/film.f90` | The three programs |
| `os/gpt.f90` | A transformer with its own backpropagation, Adam, `exp` and `log` |
| `os/art.f90`, `os/ocean.f90`, `os/sound.f90` | Graphics engine, everything that lives in the sea, synthesiser and composer |
| `os/brain.f90`, `os/fontdata.f90` | Generated: the trained weights with part of Romeo and Juliet, and the lettering |
| `browser/` | The browser's `machine.f90`, a larger copy of the lettering, and the build |
| `page/` | The page around it, in HTML and JavaScript, and the script that packs everything into one file |
| `page/pc/` | The emulated PC. Other people's work: see [`LICENSES.txt`](page/pc/LICENSES.txt) |
| `train/` | The program that trained the AI, and the two Python scripts that made the generated files |

Two things are worth knowing before changing the Fortran. The kernel has no run-time library, so a statement that quietly needs one, such as assigning a whole derived type, fails at the link step with the name of the missing routine. And `ss` in `machine.f90` is the number of pixels per unit of the design, 1 on a bare PC and 2 in the browser, so drawing code has to work at both.

## Train it

The weights came from 38 minutes on two processor cores, reading 1.1 MB of Shakespeare:

```sh
gfortran -Ofast -march=native -fopenmp -fstack-arrays os/gpt.f90 train/train.f90 -o target/train
OMP_STACKSIZE=128M ./target/train shakespeare.txt target/weights.bin 38 96 96 3 6
```

The arguments are minutes, width, context length, layers and heads. With `0` for minutes it compares the hand-written gradients with measured slopes and stops. `python3 train/export.py target/weights.bin shakespeare.txt os/brain.f90` packs the result into the source.

## Licenses

The source is MIT, like the rest of the shelf. The lettering is IBM Plex, under the SIL Open Font License ([`OFL.txt`](page/fonts/OFL.txt)). The emulated PC is v86 (BSD 2-Clause) with SeaBIOS (LGPL version 3). Shakespeare is in the public domain.
