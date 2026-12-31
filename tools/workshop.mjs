#!/usr/bin/env node
// Builds a piece from its source in workshop/<slug>/ and puts the page on the shelf.
//
//   npm run workshop                 what's in the workshop, and whether each page is up to date
//   npm run workshop -- meltpool     build it and copy it to artifacts/meltpool/index.html

import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { formatBytes } from '../src/lib/detect.mjs';
import { loadWorkshop, readStamp, sourceHash, stamp } from '../src/lib/workshop.mjs';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const page = (slug) => path.join(ROOT, 'artifacts', slug, 'index.html');
const [slug] = process.argv.slice(2).filter((a) => !a.startsWith('-'));

if (!slug) {
  const dir = path.join(ROOT, 'workshop');
  for (const name of fs.existsSync(dir) ? fs.readdirSync(dir).sort() : []) {
    const shop = loadWorkshop(ROOT, name);
    if (!shop) continue;
    const have = fs.existsSync(page(name)) ? readStamp(fs.readFileSync(page(name), 'utf8')) : null;
    console.log(`${name.padEnd(24)} ${have === sourceHash(shop) ? 'up to date' : have ? 'source is newer than the page' : 'not on the shelf yet'}  (${shop.made})`);
  }
  process.exit(0);
}

const shop = loadWorkshop(ROOT, slug);
if (!shop) {
  console.error(`✗ There is no workshop/${slug}/workshop.json`);
  process.exit(1);
}
console.log(`Building ${slug}: ${shop.build}`);
const run = spawnSync(shop.build, { cwd: shop.dir, shell: true, stdio: 'inherit' });
if (run.status !== 0) {
  console.error(`✗ The build failed. It needs: ${shop.needs}`);
  process.exit(run.status ?? 1);
}
const html = stamp(fs.readFileSync(path.join(shop.dir, shop.output), 'utf8'), sourceHash(shop));
if (!readStamp(html)) {
  console.error('✗ The page has no <meta charset="utf-8"> to put the stamp after');
  process.exit(1);
}
fs.mkdirSync(path.dirname(page(slug)), { recursive: true });
fs.writeFileSync(page(slug), html);
console.log(`✓ artifacts/${slug}/index.html, ${formatBytes(Buffer.byteLength(html))}. Next: npm run check -- ${slug}, then npm run capture -- ${slug}`);
