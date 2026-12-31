// Joins the page, its fonts and script, both builds of the Fortran, the pretend PC and the source
// into one HTML file that asks the network for nothing.
//
//     node page/pack.mjs <folder with fortrench.elf and fortrench.wasm> <output.html>
import { readFileSync, statSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { gzipSync } from 'node:zlib';

const here = dirname(fileURLToPath(import.meta.url));
const top = join(here, '..');
const [from, to] = process.argv.slice(2);
if (!to) { console.error('usage: node pack.mjs <folder of builds> <output.html>'); process.exit(1); }

// The files a reader can open on the page, with a line about each. fontdata and brain are left out: they are only numbers.
const SHOWN = [
  ['station.f90', 'os/station.f90', 'Start-up, home screen, and switching programs.'],
  ['racer.f90', 'os/racer.f90', 'The tunnel racer.'],
  ['bard.f90', 'os/bard.f90', 'The AI’s screens: speaking and learning.'],
  ['film.f90', 'os/film.f90', 'The film, scene by scene.'],
  ['gpt.f90', 'os/gpt.f90', 'The AI itself: attention, backpropagation, Adam.'],
  ['train.f90', 'train/train.f90', 'The program that trained the AI, run on Linux.'],
  ['ocean.f90', 'os/ocean.f90', 'Submarine, jellyfish, whale, fish and sea floor.'],
  ['art.f90', 'os/art.f90', 'The graphics engine.'],
  ['sound.f90', 'os/sound.f90', 'Synthesiser and composer.'],
  ['machine.f90', 'os/machine.f90', 'Boot code, ports, interrupts, timer, touch, screen, sound card.'],
  ['libc.f90', 'os/libc.f90', 'The routines a compiler expects to find.'],
  ['kernel.f90', 'os/kernel.f90', 'Where a bare PC arrives after booting.'],
  ['browser machine.f90', 'browser/machine.f90', 'The browser’s replacement for machine.f90.'],
  ['web.f90', 'browser/web.f90', 'What this page calls.'],
  ['kernel.sh', 'kernel.sh', 'The commands that build the kernel.'],
];
const read = (f) => readFileSync(join(top, f), 'utf8');
const lines = (t) => t.split('\n').length - 1;
const base64 = (f, type) => `data:${type};base64,${readFileSync(join(here, f)).toString('base64')}`;
const packed = (id, file) => `<script type="application/octet-stream" id="${id}">${gzipSync(readFileSync(file), { level: 9 }).toString('base64')}</script>`;

const source = SHOWN.map(([name, file]) => {
  const text = read(file);
  if (/<\/script|<!--/i.test(text)) throw new Error(`${file} would end the script tag it is stored in`);
  return `<script type="text/plain" id="src-${name.replace(' ', '-')}">\n${text}</script>`;
}).join('\n');
const total = SHOWN.filter(([n]) => n.endsWith('.f90')).reduce((n, [, f]) => n + lines(read(f)), 0);
const files = JSON.stringify(SHOWN.map(([name, file, about]) => [name, lines(read(file)), about]));
const kernel = join(from, 'fortrench.elf');

const fill = {
  '@KB@': String(Math.round(statSync(kernel).size / 1024)),
  '@LINES@': total.toLocaleString('en-US'),
  '<!--script-->': [
    source,
    packed('browser-build', join(from, 'fortrench.wasm')),
    packed('kernel', kernel),
    `<!-- The pretend PC: v86 0.5.553, (c) 2012 The v86 contributors, BSD 2-Clause, https://github.com/copy/v86
     with SeaBIOS 1.16.2, LGPL version 3, https://www.seabios.org
     Full license texts: https://github.com/dogum/artifact-shelf/blob/main/workshop/fortrench/page/pc/LICENSES.txt -->`,
    packed('pc-script', join(here, 'pc/libv86.js')),
    packed('pc-engine', join(here, 'pc/v86.wasm')),
    packed('pc-bios', join(here, 'pc/seabios.bin')),
    packed('pc-vga', join(here, 'pc/vgabios.bin')),
    `<script>\n{\nconst FILES = ${files};\n${readFileSync(join(here, 'page.js'), 'utf8')}}\n</script>`,
  ].join('\n'),
};
let page = readFileSync(join(here, 'page.html'), 'utf8')
  .replace(/url\((fonts\/[^)]+)\)/g, (_, f) => `url(${base64(f, 'font/woff2')})`)
  .replace('url(poster.webp)', () => `url(${base64('poster.webp', 'image/webp')})`);
for (const [mark, text] of Object.entries(fill)) {
  if (!page.includes(mark)) throw new Error(`the page has no ${mark}`);
  page = page.replace(mark, () => text);
}
writeFileSync(to, page);
console.log(`${to}: ${(Buffer.byteLength(page) / 1048576).toFixed(2)} MB, ${total} lines of Fortran on show`);
