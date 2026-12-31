// ---- time, settings, starting up ----------------------------------------------------

let share = 1, rate = 1, cost = 0, testing = false, settle = 0, single = false;
function play(on) {
  S.play = on;
  for (const id of ['play', 'play2']) { $(id).dataset.icon = on ? 'pause' : 'play'; $(id).lastChild.textContent = on ? 'Pause' : 'Play'; }
  dress($('top')); dress($('time'));
}
$('play').onclick = $('play2').onclick = () => play(!S.play);
const oneFrame = () => { play(false); single = true; };
const tempo = x => { S.tempo = x; $('full').setAttribute('aria-pressed', x === 1); $('slow').setAttribute('aria-pressed', x < 1); };
$('full').onclick = () => tempo(1);
$('slow').onclick = () => tempo(.25);
function step(way) {
  const [from, to] = way < 0 ? [kept.past, kept.next] : [kept.next, kept.past];
  if (!(way < 0 ? app.undo() : app.redo())) return;
  if (goal) leave();
  to.push(mine());
  const was = from.pop();
  if (was) { S.probes = was.probes; S.scene = was.scene; S.lamp = was.lamp; S.size = was.size; app.lamp(S.lamp); rename(was.name); sendProbes(); markScene(); }
  S.sel = null; S.room = [...app.room()]; S.base = null;
  app.reach(S.reach);
  steps(); inspect(); app.frame(0, true);
}
$('undo').onclick = () => step(-1);
$('redo').onclick = () => step(1);
const rename = n => { S.name = n; $('name').value = n; document.title = n && n !== SCENES[0][1] ? n + ' · Meltpool' : 'Meltpool'; };
$('name').onchange = e => rename(e.target.value.trim() || 'Untitled');
$('name').onkeydown = e => { if (e.key === 'Enter') canvas.focus(); };

const sceneButtons = SCENES.map(([, name, about], i) => {
  const b = make('button', { type: 'button', textContent: name, title: about });
  b.onclick = () => { leave(); load(i); };
  $('scenes').append(b);
  return b;
});
function markScene() { sceneButtons.forEach((b, i) => b.setAttribute('aria-pressed', i === S.scene)); }
// A world has just been opened, by whatever way.
function arrive() {
  S.sel = null; S.room = [...app.room()]; S.T = S.base = null; past.length = 0; landing = null;
  if (A) { A.snaps = null; A.speeds = []; A.steam = 0; }
  cost = 0; settle = 0; rate = 1;
  sendProbes(); app.reach(S.reach); markScene(); steps(); inspect();
  // One short step, so that there is something to point at even when paused.
  app.frame(1 / 240, true);
}
function load(i, keep = true) {
  if (keep && S.T) remember();
  S.scene = i; S.probes = [];
  if (S.lamp < .5 !== S.night) S.night = false;
  S.lamp = SCENES[i][0] === 'bonfire' ? .16 : 1;
  app.load(SCENES[i][0], SIZES[S.size]); app.lamp(S.lamp);
  rename(SCENES[i][1]); arrive();
  hint(SCENES[i][2]);
}

// ---- the picture's size ----------------------------------------------------------
function resize() {
  const r = canvas.getBoundingClientRect(), d = Math.min(devicePixelRatio || 1, 2);
  V = { x: r.left, y: r.top, w: Math.max(r.width, 1), h: Math.max(r.height, 1) };
  // The picture is traced smaller and filled in over a few frames, so the
  // canvas can stay sharp on dense screens.
  const cap = Math.min(1, Math.sqrt(5.2e6 / (V.w * V.h * d * d)));
  canvas.width = Math.max(2, Math.round(V.w * d * cap));
  canvas.height = Math.max(2, Math.round(V.h * d * cap));
  app?.resize(canvas.width, canvas.height);
}
// Most rays the picture may cost, whatever the size of the window.
const most = () => Math.min(1, Math.sqrt(2.6e6 / (canvas.width * canvas.height)));
const sharpen = x => { share = x; app.sharpness(share * most()); };
const fit = () => { app?.fit(0); lastShape = V.w / V.h; };
let lastShape = 0;
addEventListener('resize', () => { resize(); if (app) sharpen(share); if (Math.abs(V.w / V.h - lastShape) > .1) fit(); });
const wake = () => { if (S.sound && A?.c.state === 'suspended') A.c.resume(); };
// After a click with the mouse the keys belong to the tank again.
for (const id of ['top', 'tools', 'bottom', 'side', 'options', 'goal']) $(id).addEventListener('click', e => { if (e.detail && e.target.closest('button') && !document.querySelector('dialog[open]')) canvas.focus({ preventScroll: true }); });

// ---- every frame -------------------------------------------------------------------
let last = 0, ticks = 0, shown = 0, lived = 0, owed = 0, since = 0, fps = 0, B = new Float32Array(0);
function tick(now) {
  if (!app) return;
  requestAnimationFrame(tick);
  if (testing || now - last < 10.5) return;   // on very fast screens, skip every other one
  const took = (now - last) / 1000, gone = Math.min(took, 1 / 30);
  if (app.in_flight() > 1) return;
  last = now;
  const why = app.failure();
  if (why) { stop('This device refused part of the engine', 'What it said, in case you want to pass it on:\n' + why); return; }
  work();
  const live = (S.play || needsTime() || single) && !document.hidden;
  single = false;
  const dt = live ? gone * rate * S.tempo : 0;
  app.frame(dt, true);
  shown++; lived += gone * rate; owed += dt;
  const t = app.totals();
  if (t) {
    S.T = t; B = app.bodies();
    if (landing) { landing.seen++; land(); }
    if (live && ++fresh > 3) { past.push([now / 1000, ...t.slice(19)]); if (past.length > 2400) past.splice(0, 600); }
    listen(t, B); judge(t, B, owed); owed = 0;
  }
  if (S.sel?.type === 'body' && !app.body(S.sel.i)) { S.sel = null; inspect(); }
  drawMarks();
  if (ticks % 6 === 0) watch.forEach(f => f());

  // Keep it smooth: trace fewer rays first. Past that, let frames take up to
  // 28 ms before slowing time down, and only while that saves steps.
  const ms = app.busy_ms();
  if (ms > 0) cost += (ms - cost) * 0.08;
  if (++ticks % 30) return;
  if (live && (hold?.pour || app.taps().length) && app.left() < 200) hint('The tank is as full as this grid can take. Drain or erase something, or pick a coarser grid in Settings.');
  const span = (now - since) / 1000, pace = lived / span;
  fps = shown / span; shown = lived = 0; since = now;
  if (++settle > 2 && cost > 0) {
    if (cost > 17.5 && share > 0.46) sharpen(Math.max(0.45, share * 0.87));
    else if (cost > 28 && app.substeps(gone * rate) > 2) rate = Math.max(0.2, rate * 0.88);
    else if (cost < 23 && rate < 1) rate = Math.min(1, rate * 1.1);
    else if (cost < 12.5 && share < 1) sharpen(Math.min(1, share * 1.07));
  }
  $('pace').textContent = `${app.particles().toLocaleString('en')} particles, ${Math.round(fps)} a second` + (S.play && pace < 0.95 ? `, ${Math.round(pace * 100)}% speed` : '');
}

// Hands control back for a moment without the few milliseconds a timer costs.
const breathe = (() => { const c = new MessageChannel(), q = []; c.port1.onmessage = () => q.shift()(); return () => new Promise(r => { q.push(r); c.port2.postMessage(0); }); })();
async function drain(left = 0) { const t0 = performance.now(); while (app.in_flight() > left && performance.now() - t0 < 9000) await breathe(); }
// Runs frames as fast as the GPU takes them. Returns milliseconds per frame.
async function race(frames, each) {
  await drain();
  const t0 = performance.now();
  for (let i = 0; i < frames; i++) {
    app.frame(1 / 60, true);
    app.totals();   // tells it how fast things move
    await drain(2);
    each?.();
    if (performance.now() - t0 > 6000) { frames = i + 1; break; }
  }
  await drain();
  return (performance.now() - t0) / frames;
}
// Milliseconds a frame once things have settled. The first frames are slow for
// other reasons: programs are still being compiled, and an idle graphics card
// takes a moment to wake up. So keep going until it stops getting faster.
async function settled() {
  const t0 = performance.now();
  let before = Infinity;
  for (;;) {
    const ms = await race(before > 400 ? 2 : 6);
    if (ms > before * 0.85 || performance.now() - t0 > 25000) return Math.min(ms, before);
    before = ms;
  }
}
// Finds the finest grid this GPU keeps up with, by trying them.
async function measure() {
  hint('Getting the graphics card ready…');
  let best = 1, ms = await settled();
  if (ms > 500) throw 'slow';
  if (ms > 15) return 0;
  while (best + 1 < SIZES.length - 1 && app.holds(SIZES[best + 1])) {
    hint(`Finding the right size for this graphics card: ${inWords(app.particles_at(SIZES[best + 1]))} particles…`);
    app.load('quench', SIZES[best + 1]);
    ms = await settled();
    if (ms > 13) break;
    best++;
  }
  return best;
}

// ---- settings ------------------------------------------------------------------------
$('tomore').onclick = () => {
  const b = $('morebody');
  const sizes = make('select');
  SIZES.forEach((h, i) => { if (!i || app.holds(h)) sizes.append(make('option', { value: i, textContent: `${inWords(app.particles_at(h))} particles` })); });
  sizes.value = S.size;
  sizes.onchange = async () => {
    $('more').close();
    try {
      // The same world on another grid.
      remember();
      const w = await capture(Math.max(SIZES[S.size], .04)), scene = S.scene, kit = S.kit;
      S.size = +sizes.value; sharpen(1);
      openWorld(w, false); S.scene = scene; S.kit = kit; markScene(); inspect();
    } catch (e) { say('The size could not be changed: ' + e.message); }
  };
  const test = make('button', { type: 'button', textContent: 'Speed test' }), wide = make('button', { type: 'button', textContent: document.fullscreenElement ? 'Leave full screen' : 'Full screen', hidden: !document.fullscreenEnabled });
  test.onclick = () => { $('more').close(); $('test').showModal(); speedTest(); };
  wide.onclick = () => { $('more').close(); if (document.fullscreenElement) document.exitFullscreen(); else document.documentElement.requestFullscreen?.().catch(() => say('This window cannot go full screen.')); };
  const keys = [['Drag outside the tank, or right-drag', 'Turn the view'], ['Wheel, or pinch', 'Zoom'], ['Shift and wheel', 'Slide the view'], ['Space, full stop', 'Play or pause, one frame'], ['Ctrl Z, Ctrl Shift Z', 'Undo, redo'], ['Ctrl D, Del', 'Copy, delete'], ['Shift while dragging a thing', 'Move it up and down'], ...Object.values(tools).map(t => [t.key.toUpperCase(), t.name])];
  b.replaceChildren(
    make('label', { className: 'field' }, 'Detail of the grid, for a full pool', sizes),
    // On a phone there is no room for its button at the top.
    ...(innerWidth <= 760 ? [check('Sound', S.sound, () => $('tosound').click())] : []),
    make('footer', {}, test, wide),
    make('h3', { textContent: 'Keys' }),
    make('table', {}, make('tbody', {}, ...keys.map(([k, v]) => make('tr', {}, make('td', { textContent: k }), make('td', { textContent: v }))))));
  $('more').showModal();
};
document.querySelectorAll('dialog .close').forEach(b => { b.onclick = () => b.closest('dialog').close(); });
document.querySelectorAll('dialog').forEach(d => d.addEventListener('click', e => { if (e.target === d) d.close(); }));

// ---- speed test --------------------------------------------------------------------------
const PICTURE = ['surfaces', 'light on the floor', 'tracing light', 'clean-up', 'finishing'];
let report = '';
async function speedTest() {
  testing = true;
  const keepWorld = await capture(Math.max(SIZES[S.size], .04)).catch(() => null), scene = S.scene, size = S.size, kit = S.kit;
  const table = $('testtable').tBodies[0], stages = $('stages');
  table.textContent = stages.textContent = '';
  $('testtable').hidden = false; $('stagetitle').hidden = true;
  $('copy').disabled = $('again').disabled = true;
  $('copy').textContent = 'Copy results';
  const timers = app.time_stages(true), keep = share;
  sharpen(1);
  const lines = [], rows = [];
  let info = {};
  try { info = (await navigator.gpu.requestAdapter({ powerPreference: 'high-performance' }))?.info ?? {}; } catch { /* some browsers keep it to themselves */ }
  const card = [info.vendor, info.architecture, info.device, info.description].filter(Boolean).join(' ') || 'not named by this browser';
  for (let i = 1; i < SIZES.length && testing; i++) {
    if (!app.holds(SIZES[i])) { lines.push(`${inWords(app.particles_at(SIZES[i]))}: more memory than this browser allows`); break; }
    const name = inWords(app.particles_at(SIZES[i]));
    $('testsay').textContent = `Dropping the ball through ${name} particles, as fast as the GPU can go…`;
    app.load('quench', SIZES[i]);
    await wait(30);
    // Skip the fall; time the crash and the splash.
    const warm = await race(34), laps = {};
    let timed = 0, steps = 0, frames = 0;
    const ms = await race(36, () => {
      steps += app.substeps(1 / 60); frames++;
      const l = app.laps();
      if (!l) return;
      timed++;
      for (const x of l.split(';')) { const [n, v] = x.split('='); laps[n] = (laps[n] || 0) + +v; }
    });
    if (!testing) break;
    // And again once the splash has settled, which is how it runs most of the time.
    $('testsay').textContent = `Letting ${name} particles settle…`;
    await race(50);
    const calm = await race(24);
    if (!testing) break;
    for (const n in laps) laps[n] /= timed;
    const all = Object.entries(laps);
    const drawn = all.filter(([n]) => PICTURE.includes(n)).reduce((a, [, v]) => a + v, 0);
    const moved = all.reduce((a, [, v]) => a + v, 0) - drawn;
    const count = app.particles().toLocaleString('en');
    rows.push({ name: count, ms, laps: all, moved, drawn });
    const tr = table.insertRow();
    [count, timed ? moved.toFixed(1) : '–', timed ? drawn.toFixed(1) : '–', Math.round(1000 / ms), Math.round(1000 / calm)].forEach(x => { tr.insertCell().textContent = x; });
    lines.push(`${count} particles: ${ms.toFixed(1)} ms a frame (${Math.round(1000 / ms)} a second)` + (timed ? `, physics ${moved.toFixed(1)}, picture ${drawn.toFixed(1)}` : '') + `, ${(steps / frames).toFixed(1)} steps; once calm ${calm.toFixed(1)} ms (${Math.round(1000 / calm)} a second)`);
    if (ms > 70 || warm > 120) break;
  }
  app.time_stages(false);
  if (testing && rows.length) {
    const top = rows[rows.length - 1];
    if (top.laps.length) {
      $('stagetitle').textContent = `Where the time goes with ${top.name} particles`;
      $('stagetitle').hidden = false;
      const sorted = top.laps.slice().sort((a, b) => b[1] - a[1]), max = sorted[0][1];
      stages.append(...sorted.map(([n, v]) => { const i = make('i'); i.style.width = v / max * 100 + '%'; return make('li', {}, make('span', { textContent: n }), i, make('span', { textContent: v.toFixed(2) + ' ms' })); }));
      lines.push('', `Stages at ${top.name}:`, ...sorted.map(([n, v]) => `  ${v.toFixed(2)} ms  ${n}`));
    }
    const ok = rows.filter(r => r.ms < 17.5).pop();
    $('testsay').textContent = ok ? `This GPU keeps 60 frames a second with ${ok.name} particles.` : 'This GPU stays under 60 frames a second at every size tried.';
    if (!timers) $('testsay').textContent += ' This browser hides per-stage timers, so only whole frames are timed.';
    report = ['Meltpool speed test (version 5)', `GPU: ${card}`, `Browser: ${navigator.userAgent}`, `Canvas: ${canvas.width} x ${canvas.height}, traced at ${Math.round(most() * 100)}%`, '', ...lines].join('\n');
    $('copy').disabled = $('again').disabled = false;
    window.__report = report;
  }
  testing = false; S.size = size;
  sharpen(keep);
  if (keepWorld) { openWorld(keepWorld, false); S.scene = scene; S.kit = kit; markScene(); inspect(); } else { leave(); load(0, false); }
  last = since = performance.now(); shown = 0;
}
$('again').onclick = () => speedTest();
$('test').onclose = () => { testing = false; };
$('copy').onclick = async () => {
  try { await navigator.clipboard.writeText(report); }
  catch { const t = make('textarea', { value: report }); $('test').append(t); t.select(); document.execCommand('copy'); t.remove(); }
  $('copy').textContent = 'Copied';
};

function stop(title, why) {
  app = null; tick = () => {};
  document.querySelectorAll('dialog[open]').forEach(d => d.close());
  for (const id of ['top', 'tools', 'options', 'side', 'bottom', 'hint', 'goal', 'marks']) { $(id).hidden = true; $(id).style.display = 'none'; }
  $('walltitle').textContent = title; $('wallwhy').textContent = why;
  if (POSTER) { $('still').src = POSTER; $('still').hidden = false; }
  $('wall').hidden = false;
}

(async () => {
  dress(document);
  use('push'); $('options').hidden = true; document.body.classList.remove('opts');
  if (innerWidth <= 760) grip(false);
  hint('Starting…');
  try {
    if (!navigator.gpu) throw 'no-gpu';
    resize();
    await init({ module_or_path: await engine() });
    app = await App.start(canvas, 'quench', SIZES[1]);
    S.room = [...app.room()];
    const want = new URLSearchParams(location.search).get('size') ?? (location.hash.match(/size-(\d)/) || [])[1];
    sharpen(1);
    S.size = want != null ? clamp(+want, 0, SIZES.length - 1) : await measure();
    resize(); fit(); sharpen(1);
    const link = location.hash.match(/[#&]s=([\w-]+)/)?.[1];
    let opened = false;
    if (link) {
      try { openWorld(await unpack(from64(link)), false); opened = true; hint('This scene came with the link. Change what you like: it is your own copy.'); }
      catch (e) { console.error(e); say('The scene in this link could not be read. Here is another.'); }
    }
    if (!opened) load(0, false);
    if (!link) hint('Drag to push things about. Pick a tool on the left, or a scene below.');
    use('push'); $('options').hidden = true; document.body.classList.remove('opts');
    last = since = performance.now();
    window.__app = app; window.__S = S;
    requestAnimationFrame(tick);
  } catch (e) {
    console.error(e);
    if (e === 'slow') stop('This machine is too slow to run it live', 'WebGPU works here, but without a graphics card behind it each frame takes most of a second. This is what it looks like.');
    else stop('This browser can’t run it live', e === 'no-gpu' || /adapter|webgpu/i.test(String(e))
      ? 'Meltpool needs WebGPU, which this browser or graphics card doesn’t offer. Current Chrome, Edge and Safari have it. This is what it looks like.'
      : 'It stopped while starting: ' + (e?.message || e));
  }
})();
addEventListener('hashchange', async () => {
  const link = location.hash.match(/[#&]s=([\w-]+)/)?.[1];
  if (link && app) try { const w = await unpack(from64(link)); leave(); openWorld(w); } catch { say('The scene in this link could not be read.'); }
});
