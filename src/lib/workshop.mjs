// The workshop: source for pieces that are built from something other than the page itself.
//
// workshop/<slug>/ holds the source, and workshop/<slug>/workshop.json says how it becomes a page:
//   build    command that makes it, run in that folder
//   output   the single HTML file it leaves behind, relative to that folder
//   sources  files and folders the page is made from; a change in any of them means a new build
//   made     what it's written in, for the label ("Rust and WGSL")
//   needs    what has to be installed to build it
//   medium   optional: what the label says it runs on, when what detect.mjs finds first isn't it
//
// `npm run workshop -- <slug>` builds the page, stamps it with a hash of its sources and puts it on
// the shelf. `npm run check` works the hash out again and says when the two have drifted apart.

import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';

const SKIP = new Set(['target', 'dist', 'node_modules', '.DS_Store']);

export function loadWorkshop(root, slug) {
  const dir = path.join(root, 'workshop', slug);
  const file = path.join(dir, 'workshop.json');
  if (!fs.existsSync(file)) return null;
  return { slug, dir, path: `workshop/${slug}`, ...JSON.parse(fs.readFileSync(file, 'utf8')) };
}

// Every source file, by path from the piece's folder, in an order that is the same everywhere.
export function sourceFiles(shop) {
  const out = [];
  const walk = (rel) => {
    const at = path.join(shop.dir, rel);
    if (fs.statSync(at).isDirectory()) {
      for (const name of fs.readdirSync(at)) if (!SKIP.has(name)) walk(`${rel}/${name}`);
    } else out.push(rel);
  };
  for (const s of shop.sources) walk(s);
  return out.sort();
}

export function sourceHash(shop) {
  const h = crypto.createHash('sha256');
  for (const f of sourceFiles(shop)) {
    // Text goes in with the line ends git stores, so a Windows checkout gives the same hash.
    const bytes = fs.readFileSync(path.join(shop.dir, f));
    const text = bytes.includes(0) ? bytes : Buffer.from(bytes.toString('utf8').replace(/\r\n/g, '\n'));
    h.update(`${f}\0${text.length}\0`).update(text);
  }
  return h.digest('hex').slice(0, 16);
}

const STAMP = /<meta name="workshop" content="([^"]*)">\n?/;
export const readStamp = (html) => html.match(STAMP)?.[1] ?? null;
export const stamp = (html, hash) => html.replace(STAMP, '').replace(/<meta charset="utf-8">\n?/i, (m) => `${m.trimEnd()}\n<meta name="workshop" content="${hash}">\n`);
