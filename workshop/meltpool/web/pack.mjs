// Joins the page, its styles, fonts and scripts, the engine and a picture for
// browsers that cannot run it into one HTML file that asks the network for nothing.
//
//     node web/pack.mjs <folder from wasm-bindgen> <output.html>
import { readFileSync, readdirSync, writeFileSync, existsSync } from 'node:fs';
import { gzipSync } from 'node:zlib';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const here = dirname(fileURLToPath(import.meta.url));
const [from, to] = process.argv.slice(2);
if (!to) { console.error('usage: node pack.mjs <wasm-bindgen folder> <output.html>'); process.exit(1); }

const text = f => readFileSync(join(here, f), 'utf8');
const glue = readFileSync(join(from, 'meltpool.js'), 'utf8')
  .replace(/^export (class|function|async function)/gm, '$1')
  .replace(/^export \{[^}]*\};?\s*$/gm, '')
  .replace(/new URL\('meltpool_bg\.wasm', import\.meta\.url\)/g, 'undefined');
if (/^export /m.test(glue)) throw new Error('an export is left in the glue');
const start = glue.match(/async function (__wbg_init)\(/)?.[1];
if (!start) throw new Error('no start function in the glue');

const wasm = gzipSync(readFileSync(join(from, 'meltpool_bg.wasm')), { level: 9 }).toString('base64');
const poster = existsSync(join(here, 'poster.webp')) ? 'data:image/webp;base64,' + readFileSync(join(here, 'poster.webp')).toString('base64') : '';
const parts = readdirSync(join(here, 'js')).filter(f => f.endsWith('.js')).sort().map(f => text('js/' + f)).join('\n');
const engine = `// ---- the engine: Rust, compiled to WebAssembly, gzipped, as text -------------------
const engine = async () => {
  const bytes = Uint8Array.from(atob(document.getElementById('engine').textContent.trim()), c => c.charCodeAt(0));
  return new Response(new Blob([bytes]).stream().pipeThrough(new DecompressionStream('gzip')), { headers: { 'content-type': 'application/wasm' } });
};
const init = ${start};
`;
const script = `<script type="application/octet-stream" id="engine">${wasm}</script>\n<script type="module">\n{\n${glue}\nconst POSTER = '${poster}';\n${engine}\n${parts}\n}\n</script>`;
const css = text('studio.css').replace(/url\((fonts\/[^)]+)\)/g, (_, f) => `url(data:font/woff2;base64,${readFileSync(join(here, f)).toString('base64')})`);
const page = text('page.html').replace('/*css*/', () => css).replace('<!--script-->', () => script);
writeFileSync(to, page);
console.log(`${to}: ${(page.length / 1024).toFixed(0)} KB, engine ${(wasm.length / 1024).toFixed(0)} KB of it`);
