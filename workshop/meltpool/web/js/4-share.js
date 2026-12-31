// ---- saving, opening, sharing, recording --------------------------------------
//
// A saved world is a little JSON (the room, bodies, taps, drains, probes, where
// the camera is) and a map of what fills the tank, a small cube at a time. A
// link holds the same with bigger cubes, squeezed into the address.

const wait = ms => new Promise(r => setTimeout(r, ms));
async function tankMap(cube) {
  app.save(cube);
  for (const t0 = performance.now(); performance.now() - t0 < 40000;) {
    const m = app.saved();
    if (m) return m;
    if (document.hidden) app.frame(0, false);
    await wait(12);
  }
  throw new Error('the graphics card did not answer');
}
const short = list => Array.from(list, x => +x.toFixed(3));
async function capture(cube) {
  const map = await tankMap(cube);
  return {
    head: { meltpool: 5, name: S.name, room: short(app.room()), bodies: short(app.bodies()), taps: short(app.taps()), drains: short(app.drains()), probes: S.probes.map(short), view: short(app.view_from()), lamp: S.lamp },
    map,
  };
}
const squeeze = async (bytes, way) => new Uint8Array(await new Response(new Blob([bytes]).stream().pipeThrough(way === 'in' ? new CompressionStream('deflate-raw') : new DecompressionStream('deflate-raw'))).arrayBuffer());
async function pack({ head, map }) {
  const text = new TextEncoder().encode(JSON.stringify(head)), all = new Uint8Array(4 + text.length + map.length);
  new DataView(all.buffer).setUint32(0, text.length);
  all.set(text, 4); all.set(map, 4 + text.length);
  return squeeze(all, 'in');
}
async function unpack(bytes) {
  const all = await squeeze(bytes, 'out'), n = new DataView(all.buffer).getUint32(0);
  return { head: JSON.parse(new TextDecoder().decode(all.subarray(4, 4 + n))), map: all.slice(4 + n) };
}
const to64 = b => { let s = ''; for (let i = 0; i < b.length; i += 8192) s += String.fromCharCode(...b.subarray(i, i + 8192)); return btoa(s).replaceAll('+', '-').replaceAll('/', '_').replaceAll('=', ''); };
const from64 = s => Uint8Array.from(atob(s.replaceAll('-', '+').replaceAll('_', '/')), c => c.charCodeAt(0));

function openWorld({ head, map }, keep = true) {
  if (!Array.isArray(head?.room) || head.room.length < 8 || !Array.isArray(head.bodies)) throw new Error('that is not a Meltpool scene');
  if (keep) remember();
  // Never trust a file: keep every number inside what the engine can take.
  const num = (x, lo, hi, or = lo) => Number.isFinite(x) ? clamp(x, lo, hi) : or;
  const r = head.room, room = [num(r[0], 1, 6, 3.6), num(r[1], 1, 3.4, 2.4), num(r[2], .6, 3.4, 2), num(r[3], 0, 30, 9.81), num(r[4], -60, 100, 20), num(r[5], 1, 250, 60), +(r[6] > .5), num(r[7], .1, 60, 9)];
  const nums = (list, per, most) => new Float32Array((list ?? []).slice(0, per * most).map(x => num(x, -1e4, 1e4, 0)));
  const bodies = nums(head.bodies, ROW, 64);
  for (let i = 0; i < bodies.length; i += ROW) { for (let k = 0; k < 3; k++) { bodies[i + F.pos + k] = clamp(bodies[i + F.pos + k], 0, room[k]); bodies[i + 1 + k] = clamp(bodies[i + 1 + k], 0, 3); } bodies[i + F.rho] = clamp(bodies[i + F.rho], .02, 25); if (bodies[i + F.a] < .01) bodies[i + F.a] = .05; }
  // A big room may be more than the graphics card can hold at this detail.
  const wanted = S.size;
  while (S.size > 0 && !app.fits(new Float32Array(room), map, SIZES[S.size])) S.size--;
  app.open(new Float32Array(room), bodies, nums(head.taps, 10, 8), nums(head.drains, 4, 8), map, SIZES[S.size]);
  S.room = room;
  S.probes = (head.probes ?? []).slice(0, 4).map(p => inside(p.map(x => num(x, 0, 6, 0))));
  S.lamp = num(head.lamp, 0, 1, 1); app.lamp(S.lamp);
  if (head.view?.length === 6) app.look_from(new Float32Array(head.view.map(x => num(x, -20, 20, 1))));
  S.scene = -1; S.kit = null;
  rename(String(head.name || 'Shared scene').slice(0, 60));
  arrive();
  if (S.size < wanted) hint('That is more than this graphics card can hold at that detail, so the grid is coarser now.');
}
async function resizeRoom(k, x) {
  try {
    remember();
    const now = await capture(SIZES[S.size]);
    // A wider room gets empty space, not stretched water: cut or extend the map.
    const old = now.head.room.slice(0, 3), room = [...now.head.room];
    room[k] = x;
    const [a, b, c] = now.map, n = [a, b, c], m = n.map((v, i) => clamp(Math.round(v * room[i] / old[i]), 1, 255));
    const total = a * b * c, size = m[0] * m[1] * m[2], next = new Uint8Array(3 + 2 * size);
    next.set(m);
    for (let z = 0; z < Math.min(c, m[2]); z++) for (let y = 0; y < Math.min(b, m[1]); y++) for (let q = 0; q < Math.min(a, m[0]); q++) {
      const i = q + a * (y + b * z), j = q + m[0] * (y + m[1] * z);
      next[3 + j] = now.map[3 + i]; next[3 + size + j] = now.map[3 + total + i];
    }
    const kit = S.kit, scene = S.scene;
    openWorld({ head: { ...now.head, room }, map: next }, false);
    S.kit = kit; S.scene = scene;
    inspect();
  } catch (e) { say('The room could not be changed: ' + e.message); }
}

const fileName = ext => (S.name || 'meltpool').toLowerCase().replace(/[^a-z0-9]+/g, '-').replace(/^-|-$/g, '') + '.' + ext;
function download(blob, name) {
  const a = make('a', { href: URL.createObjectURL(blob), download: name });
  document.body.append(a); a.click(); a.remove();
  setTimeout(() => URL.revokeObjectURL(a.href), 20000);
}
// Inside Claude, or on somebody else's page, the address in the bar is not ours to share.
const framed = 'claude' in window || /claude/.test(location.hostname) || (() => { try { return !top.location.href; } catch { return true; } })();

async function linkTo() {
  // Bigger cubes until it fits in what chat apps and mail let through.
  for (const cube of [.1, .13, .17, .22]) {
    const text = to64(await pack(await capture(cube)));
    if (text.length < 7600 || cube === .22) return location.href.split('#')[0] + '#s=' + text;
  }
}
async function copyLink() {
  const link = linkTo();
  try {
    // Asked for now, while the click still counts; filled in when it is ready.
    if (window.ClipboardItem) await navigator.clipboard.write([new ClipboardItem({ 'text/plain': link.then(t => new Blob([t], { type: 'text/plain' })) })]);
    else await navigator.clipboard.writeText(await link);
    say('Link copied. Whoever opens it gets this scene as it is now.');
  } catch {
    const field = make('input', { type: 'text', readOnly: true, value: await link, ariaLabel: 'Link to this scene' });
    field.style.cssText = 'grid-column:1/-1;height:42px;padding:0 12px;background:var(--deep);border:1px solid var(--line)';
    openShare(); $('sharecards').prepend(field); field.select();
  }
}
async function saveFile() {
  const w = await capture(Math.max(SIZES[S.size], .05));
  const text = JSON.stringify({ ...w.head, map: to64(await squeeze(w.map, 'in')) }, null, 1);
  download(new Blob([text], { type: 'application/json' }), fileName('meltpool.json'));
}
async function openFile(file) {
  try {
    if (file.size > 3e7) throw new Error('that file is too big for a scene');
    const { map, ...head } = JSON.parse(await file.text());
    const cubes = map ? await squeeze(from64(map), 'out') : new Uint8Array(0);
    leave();
    openWorld({ head, map: cubes });
    say(`Opened “${S.name}”.`);
  } catch (e) { say('That file could not be opened: ' + (e instanceof SyntaxError ? 'it is not a scene' : e.message)); }
}
$('file').onchange = e => { if (e.target.files[0]) openFile(e.target.files[0]); e.target.value = ''; };
addEventListener('dragover', e => e.preventDefault());
addEventListener('drop', e => { e.preventDefault(); if (app && e.dataTransfer.files[0]) openFile(e.dataTransfer.files[0]); });

async function photo() {
  app.take_picture();
  const [w, h] = [canvas.width, canvas.height];
  for (const t0 = performance.now(); performance.now() - t0 < 20000;) {
    await wait(15);
    const px = app.picture();
    if (!px) continue;
    const c = make('canvas', { width: w, height: h });
    c.getContext('2d').putImageData(new ImageData(new Uint8ClampedArray(px), w, h), 0, 0);
    c.toBlob(b => download(b, fileName('png')));
    return;
  }
  say('The picture did not come out. Try again.');
}
let film = null;
function record() {
  if (film) { film.stop(); return; }
  const stream = canvas.captureStream(60);
  const heard = soundTrack();
  if (heard) stream.addTrack(heard);
  const type = ['video/mp4;codecs=avc1.640028', 'video/webm;codecs=vp9', 'video/webm'].find(t => MediaRecorder.isTypeSupported(t));
  if (!type) { say('This browser cannot record.'); return; }
  const bits = [];
  film = new MediaRecorder(stream, { mimeType: type, videoBitsPerSecond: 14e6 });
  film.ondataavailable = e => bits.push(e.data);
  film.onstop = () => { film = null; clearTimeout(limit); $('toshare').lastChild.textContent = 'Share'; download(new Blob(bits, { type }), fileName(type.includes('mp4') ? 'mp4' : 'webm')); say('Clip saved.'); };
  film.start(500);
  const limit = setTimeout(() => film?.stop(), 60000);
  $('toshare').lastChild.textContent = 'Stop recording';
  say('Recording. Press Stop recording when you have it, at most a minute.');
}

function openShare() {
  const card = (ic, title, text, go) => {
    const b = make('button', { type: 'button' }, icon(ic), make('span', { textContent: title }), make('small', { textContent: text }));
    b.onclick = async () => { $('share').close(); try { await go(); } catch (e) { say('That did not work: ' + e.message); } };
    return b;
  };
  $('sharecards').replaceChildren(
    ...(framed ? [] : [card('link', 'Copy a link', 'Opens this scene, as it is now, for anyone with the link.', copyLink)]),
    card('save', 'Save to a file', 'Finer than a link, and yours to keep.', saveFile),
    card('open', 'Open a file', 'Or drop one on the window.', () => $('file').click()),
    card('film', 'Record a clip', 'Up to a minute of video, with sound if it is on.', record),
    card('photo', 'Take a picture', 'The view without the controls.', photo));
  $('share').showModal();
}
$('toshare').onclick = () => { if (film) film.stop(); else openShare(); };
