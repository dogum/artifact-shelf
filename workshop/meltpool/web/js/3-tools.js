// ---- tools: what the hand does in the tank ---------------------------------

// The part of the window the tank is shown in.
let V = { x: 0, y: 0, w: 1, h: 1 };
const at = e => [(e.clientX - V.x) / V.w * 2 - 1, 1 - (e.clientY - V.y) / V.h * 2];
const onScreen = p => { const [x, y, z] = app.project(p[0], p[1], p[2]); return [(x + 1) * V.w / 2, (1 - y) * V.h / 2, z]; };
const inside = (p, e = [0, 0, 0]) => p.map((x, k) => clamp(x, Math.min(e[k], S.room[k] / 2), Math.max(S.room[k] - e[k], S.room[k] / 2)));

// Tool: icon, name, key, what to say, engine tool it holds (if any).
const TOOLS = [
  ['select', 'Select', 'v', 'Click a thing to select it. Drag it to move it.'],
  ['push', 'Push', 'g', 'Drag to push things about, or grab one and pull it along.', 0],
  null,
  ['pour', 'Pour', 'p', 'Hold to pour. Move to spread it.'],
  ['add', 'Add', 'a', 'Click where it should go. Hold Shift to place several.'],
  ['tap', 'Tap', 't', 'Click where water should come down. It runs until you remove it.'],
  ['drain', 'Drain', 'd', 'Click the floor or a wall to make a hole there.'],
  null,
  ['heat', 'Heat', 'h', 'Hold to heat. Wood catches fire, ice melts, water boils.', 1],
  ['freeze', 'Freeze', 'f', 'Hold to freeze water into ice.', 2],
  ['cut', 'Cut', 'c', 'Drag across ice, rock, sand or jelly to cut right through.', 4],
  ['erase', 'Erase', 'e', 'Drag to remove what fills the tank. Click a thing to remove it.', 3],
  null,
  ['probe', 'Probe', 'm', 'Click to measure there: heat, pressure, speed. Up to four.'],
];
const tools = {};
for (const t of TOOLS) {
  if (!t) { $('tools').append(make('hr')); continue; }
  const [id, name, key, tip, engine] = t;
  const b = make('button', { type: 'button', title: `${name} (${key.toUpperCase()})` }, icon(id), name);
  b.onclick = () => use(id, true);
  $('tools').append(b);
  tools[id] = { id, name, key, tip, engine, b };
}

function use(id, toggled) {
  if (S.kit && !S.kit.tools.includes(id)) return;
  const same = S.tool === id;
  S.tool = id;
  if (id !== 'select' && S.sel) { S.sel = null; inspect(); drawMarks(); }
  for (const t of Object.values(tools)) t.b.setAttribute('aria-pressed', t.id === id);
  hint(tools[id].tip);
  canvas.style.cursor = id === 'select' ? 'default' : 'crosshair';
  const shown = !$('options').hidden;
  options(id);
  // On a small screen the options cover the view: a second tap puts them away.
  if (toggled && same && shown && innerWidth <= 760) $('options').hidden = true;
  document.body.classList.toggle('opts', !$('options').hidden);
}

function options(id) {
  const o = $('options'), kit = S.kit;
  o.textContent = '';
  o.hidden = true;
  const reach = name => slider(name, { min: .06, max: .6, value: S.reach, log: true, show: x => cm(x * 2), mark: false, go: x => { S.reach = x; app.reach(x); } });
  const add = (...x) => { o.append(...x); o.hidden = false; };
  if (id === 'pour') {
    const kinds = kit?.pour ?? POURS;
    if (!kinds.includes(S.pour.kind)) { S.pour.kind = kinds[0]; S.pour.temp = KINDS[kinds[0]].temp; }
    const k = KINDS[S.pour.kind];
    add(make('h2', { textContent: 'Pour' }), kindTiles(S.pour.kind, n => { S.pour.kind = n; S.pour.temp = KINDS[n].temp; options('pour'); }, kinds),
      slider('Temperature', { min: k.lo, max: k.hi, step: 1, value: S.pour.temp, show: degrees, mark: false, go: x => { S.pour.temp = x; } }),
      slider('Width', { min: .03, max: .3, value: S.pour.width, show: x => cm(x * 2), mark: false, go: x => { S.pour.width = x; } }));
  } else if (id === 'add') {
    for (const [group, list] of CATALOG) {
      const open = list.filter(([n]) => !kit?.add || kit.add.includes(n));
      if (!open.length) continue;
      if (!kit?.add || kit.add.includes(S.add)) { /* keep it */ } else S.add = open[0][0];
      add(make('h2', { textContent: group }), choice(open.map(([n]) => [n, n]), S.add, n => {
        S.add = n;
        o.querySelectorAll('button').forEach(b => b.setAttribute('aria-pressed', b.textContent === n));
      }, 'tiles'));
    }
  } else if (id === 'tap') {
    const kinds = kit?.pour ?? POURS;
    if (!kinds.includes(S.tap.kind)) { S.tap.kind = kinds[0]; S.tap.temp = KINDS[kinds[0]].temp; }
    add(make('h2', { textContent: 'New tap' }), kindTiles(S.tap.kind, n => { S.tap.kind = n; S.tap.temp = KINDS[n].temp; }, kinds));
  } else if (['push', 'heat', 'freeze', 'erase'].includes(id)) {
    add(reach(id === 'push' ? 'Size of the hand' : id === 'erase' ? 'Size of the eraser' : 'Size of the ' + (id === 'heat' ? 'flame' : 'cold spot')));
  }
}

// ---- placing things ------------------------------------------------------------
// Where the hand points, a few frames ago: place, body or -1, 0 nothing 1
// something 2 floor or wall.
const pointed = () => { const [x, y, z, b, hit] = app.picked(); return hit ? { p: [x, y, z], body: b, wall: hit === 2 } : null; };
const find = name => CATALOG.flatMap(([, l]) => l).find(([n]) => n === name)?.[1]();

function putDown(what, p) {
  if (!Array.isArray(what)) {
    const at = inside([p[0], p[1] + what.half[1] + .02, p[2]], what.half);
    const temp = KINDS[what.kind].temp;
    if (!app.add_block(what.kind, temp, new Float32Array(add3(at, what.half, -1)), new Float32Array(add3(at, what.half)))) say('There is no room for more. Erase something, or drain some of it.');
    return [];
  }
  // Rows without a place of their own stand with their foot at the point.
  const rows = what.map(v => [...v]);
  const lone = rows.length === 1;
  if (lone) {
    const e = roomBox(rows[0]);
    // Machines on a hinge of their own keep the height their hinge has.
    const y = rows[0][F.hold] === 2 ? rows[0][F.at + 1] : e[1] + .005;
    const c = inside([p[0], p[1] + Math.max(y, e[1] + .005), p[2]], e);
    c.forEach((x, k) => { rows[0][F.pos + k] = x; if (rows[0][F.hold] === 2) rows[0][F.at + k] = x; });
  } else {
    const lo = [9, 9, 9], hi = [-9, -9, -9];
    rows.forEach(v => roomBox(v).forEach((e, k) => { lo[k] = Math.min(lo[k], v[F.pos + k] - e); hi[k] = Math.max(hi[k], v[F.pos + k] + e); }));
    const shift = [0, 1, 2].map(k => clamp(p[k] + (k === 1 ? .005 : 0), -lo[k] + .005, S.room[k] - hi[k] - .005));
    rows.forEach(v => { for (let k = 0; k < 3; k++) { v[F.pos + k] += shift[k]; v[F.at + k] += shift[k]; } });
  }
  const slots = [];
  for (const v of rows) {
    if (v[F.mate] >= 0) v[F.mate] = slots[v[F.mate]] ?? -1;
    const i = app.add_body(new Float32Array(v));
    if (i < 0) { say('That is as many things as one tank can hold: 64.'); break; }
    slots.push(i);
  }
  return slots;
}
function addTap(hit) {
  const taps = [...app.taps()];
  if (taps.length >= 80) { say('Eight taps are the most.'); return; }
  const r = S.tap.width, [x, y, z] = hit.p, n = [0, 1, 2].map(k => (hit.p[k] < .02 ? 1 : hit.p[k] > S.room[k] - .02 ? -1 : 0));
  const wall = hit.wall && y > .12 && (n[0] || n[2]);
  const pos = wall ? inside([x + n[0] * .12, y, z + n[2] * .12], [r, r, r]) : inside([x, Math.max(y + .8, S.room[1] - .35), z], [r, r + .1, r]);
  const dir = wall ? [n[0] * .8, -.6, n[2] * .8].map((v, _, a) => v / Math.hypot(...a)) : [0, -1, 0];
  taps.push(S.tap.kind, S.tap.temp, ...pos, ...dir, r, S.tap.speed);
  app.set_taps(new Float32Array(taps));
  select({ type: 'tap', i: taps.length / 10 - 1 });
}
function addDrain(p) {
  const all = [...app.drains()];
  if (all.length >= 32) { say('Eight drains are the most.'); return; }
  all.push(...p, .1);
  app.set_drains(new Float32Array(all));
  select({ type: 'drain', i: all.length / 4 - 1 });
}
function addProbe(hit) {
  if (S.probes.length >= 4) { say('Four probes are the most. Delete one first.'); return; }
  S.probes.push(inside([hit.p[0], hit.wall ? hit.p[1] : hit.p[1] - .15, hit.p[2]], [.03, .03, .03]));
  sendProbes();
  select({ type: 'probe', i: S.probes.length - 1 });
}
// What comes back for a moment after a change is still about the old places.
let fresh = 0;
const sendProbes = () => { app.set_probes(new Float32Array(S.probes.flat())); past.length = 0; fresh = 0; };
function select(s) { if (s) use('select'); S.sel = s; inspect(); if (s && innerWidth <= 760) grip(true); }

// In a challenge the things in the tank are part of the puzzle. Taps, drains and
// probes are the player's own.
const fixed = s => s?.type === 'body' && S.kit && !S.kit.edit;
function removeSel() {
  const s = S.sel;
  if (!s) return;
  if (fixed(s)) { say('That belongs to the challenge.'); return; }
  remember();
  if (s.type === 'body') app.remove_body(s.i);
  const drop = (all, n) => { all.splice(s.i * n, n); return new Float32Array(all); };
  if (s.type === 'tap') app.set_taps(drop([...app.taps()], 10));
  if (s.type === 'drain') app.set_drains(drop([...app.drains()], 4));
  if (s.type === 'probe') { S.probes.splice(s.i, 1); sendProbes(); }
  S.sel = null; inspect();
}
function duplicate() {
  if (S.sel?.type !== 'body') return;
  if (fixed(S.sel)) { say('That belongs to the challenge.'); return; }
  const v = [...app.body(S.sel.i)], e = roomBox(v);
  remember();
  // Beside it, on whichever side has room.
  const step = v[F.pos] + 3 * e[0] + .02 < S.room[0] ? 2 * e[0] + .02 : -2 * e[0] - .02;
  v[F.pos] += step; v[F.at] += step;
  for (let k = 0; k < 3; k++) v[F.vel + k] = 0;
  const i = app.add_body(new Float32Array(v));
  if (i >= 0) { S.sel = { type: 'body', i }; inspect(); } else say('That is as many things as one tank can hold: 64.');
}

// ---- the pointer ---------------------------------------------------------------
const fingers = new Map();
let mode = null, cursor = null, pinch = null, hold = null, over = null;
// Time runs while a tool that needs it is held, even when paused.
const needsTime = () => mode === 'tool' && S.tool !== 'select' && S.tool !== 'add' && !(S.tool === 'push' && !S.play && hold?.body);

canvas.onpointerdown = e => {
  if (!app) return;
  canvas.setPointerCapture(e.pointerId);
  canvas.focus({ preventScroll: true });
  wake();
  if (innerWidth <= 760 && !$('options').hidden) { $('options').hidden = true; document.body.classList.remove('opts'); }
  fingers.set(e.pointerId, [e.clientX, e.clientY]);
  if (fingers.size === 2) { letGo(); mode = 'orbit'; pinch = null; return; }
  const [x, y] = at(e);
  if (e.button === 1 || e.button === 2) { mode = e.shiftKey ? 'pan' : 'orbit'; return; }
  const in_ = app.over_tank(x, y);
  cursor = [x, y];
  const t = tools[S.tool];
  if (S.tool === 'select') {
    const b = app.body_at(x, y);
    if (b < 0) { mode = 'orbit'; hold = { away: true, x: e.clientX, y: e.clientY }; return; }
    if (!(S.sel?.type === 'body' && S.sel.i === b)) { S.sel = { type: 'body', i: b }; inspect(); }
    const v = app.body(b), locked = S.kit && !S.kit.edit;
    mode = 'tool';
    if (S.play && v[F.hold] !== 1) { hold = { pull: true }; app.press(0, x, y, true); return; }
    if (locked) { mode = null; return; }
    hold = { body: b, start: at3(v, F.pos), from: planeAt(x, y, v[F.pos + 1]), y, fresh: true };
    return;
  }
  if (!in_) { mode = 'orbit'; return; }
  mode = 'tool';
  if (t.engine != null) {
    if (S.tool === 'erase') { const b = app.body_at(x, y); if (b >= 0 && !(S.kit && !S.kit.edit)) { remember(); app.remove_body(b); mode = null; return; } }
    if (S.tool !== 'push' || !S.play) remember();
    app.press(t.engine, x, y, true);
    hold = {};
  } else if (S.tool === 'pour') { remember(); hold = { pour: true }; app.press(5, x, y, true); }
  else hold = { place: true, shift: e.shiftKey };   // added when let go, once it is known where
};
canvas.onpointermove = e => {
  over = at(e);
  const old = fingers.get(e.pointerId);
  if (!old || !app) return;
  const now = [e.clientX, e.clientY], dx = (now[0] - old[0]) / V.w, dy = (now[1] - old[1]) / V.h;
  fingers.set(e.pointerId, now);
  if (fingers.size === 2) {
    const [a, b] = [...fingers.values()], d = Math.hypot(a[0] - b[0], a[1] - b[1]), m = [(a[0] + b[0]) / 2 / V.w, (a[1] + b[1]) / 2 / V.h];
    if (pinch) { app.zoom(pinch.d / d); app.pan(m[0] - pinch.m[0], m[1] - pinch.m[1]); app.orbit(dx / 2, dy / 2); }
    pinch = { d, m };
    return;
  }
  if (mode === 'orbit') { if (hold?.away && Math.hypot(now[0] - hold.x, now[1] - hold.y) > 5) hold = null; app.orbit(dx, dy); }
  else if (mode === 'pan') app.pan(dx, dy);
  else if (mode === 'tool') {
    cursor = at(e);
    if (hold?.body != null) dragBody(e);
  }
};
const planeAt = (x, y, h) => {
  const r = app.ray(x, y), t = (h - r[1]) / r[4];
  return t > 0 && t < 30 ? [r[0] + r[3] * t, h, r[2] + r[5] * t] : null;
};
function dragBody(e) {
  const v = app.body(hold.body);
  if (!v) return;
  if (hold.fresh) { remember(); hold.fresh = false; }
  const [x, y] = at(e);
  let to;
  if (e.shiftKey) { const d = Math.max(app.project(...hold.start)[2], .5); to = [v[F.pos], hold.start[1] + (y - hold.y) * d * .34, v[F.pos + 2]]; }
  else { const p = planeAt(x, y, hold.start[1]); if (!p || !hold.from) return; to = add3(hold.start, add3(p, hold.from, -1)); to[1] = v[F.pos + 1]; }
  app.place_body(hold.body, ...inside(to, roomBox(v)));
}
function letGo(e) {
  if (!app) return;
  if (hold?.away) { if (S.sel) { S.sel = null; inspect(); } pickMark(e); }
  if (hold?.place && mode === 'tool' && e) landing = { tool: S.tool, at: cursor, shift: e.shiftKey, seen: 0 };
  app.pour(undefined); app.release();
  if (hold && !hold.away) S.base = null;
  mode = hold = cursor = null;
}
// A click is carried out once the engine has said what is under it, a frame or
// three later.
let landing = null;
function land() {
  if (!landing || landing.seen < 2) return;
  const { tool, shift } = landing, hit = pointed();
  landing = null;
  if (!hit) return;
  remember();
  if (tool === 'add') {
    const slots = putDown(find(S.add), hit.p);
    if (slots.length === 1 && !shift && !S.kit && innerWidth > 760) select({ type: 'body', i: slots[0] });
  } else if (tool === 'tap') addTap(hit);
  else if (tool === 'drain') addDrain(hit.p);
  else if (tool === 'probe') addProbe(hit);
  S.base = null;
}
const up = e => {
  fingers.delete(e.pointerId);
  if (mode) letGo(e);
  if (e.pointerType !== 'mouse') over = null;
  pinch = null;
};
canvas.onpointerup = up;
canvas.onpointercancel = e => { if (hold) hold.place = hold.away = false; up(e); };
canvas.onpointerleave = () => { if (!fingers.size) over = null; };
canvas.oncontextmenu = e => e.preventDefault();
canvas.addEventListener('wheel', e => { e.preventDefault(); if (e.shiftKey) app?.pan(-e.deltaX / V.w, -e.deltaY / V.h); else app?.zoom(Math.exp(e.deltaY * .0012)); }, { passive: false });

// Every frame: what the held tool does next.
function work() {
  if (landing) app.press(5, ...landing.at, false);
  else if (mode === 'tool' && cursor) {
    const t = tools[S.tool];
    if (hold?.pull) app.press(0, ...cursor, false);
    else if (t.engine != null) app.press(t.engine, ...cursor, false);
    else if (hold?.pour) {
      app.press(5, ...cursor, false);
      const hit = pointed();
      if (hit) {
        const r = S.pour.width, p = inside([hit.p[0], Math.min(hit.p[1] + .55, S.room[1] - .15), hit.p[2]], [r, .1, r]);
        hold.at = p;
        app.pour(new Float32Array([S.pour.kind, S.pour.temp, ...p, 0, -1, 0, r, 1.6]));
      }
    } else app.press(5, ...cursor, false);
  } else if (over && ['pour', 'add', 'tap', 'drain', 'probe'].includes(S.tool) && app.over_tank(...over)) app.press(5, ...over, false);
  else app.release();
}

// ---- marks over the picture: selection, handles, taps, probes ---------------------
const M = $('marks');
const AX = [['#ff6b5e', [1, 0, 0]], ['#7ddc6f', [0, 1, 0]], ['#6aa8ff', [0, 0, 1]]];
const box = svg('path', { class: 'box' });
const ghost = svg('path', { class: 'ghost' });
const arrows = AX.map(([c, d], k) => {
  const g = svg('g', { class: 'grab' }, svg('line', { stroke: c }), svg('circle', { class: 'reach', r: 17 }), svg('circle', { r: 7, fill: c }));
  g.addEventListener('pointerdown', e => grab(e, 'move', k));
  return g;
});
const turner = svg('g', { class: 'grab' }, svg('circle', { class: 'reach', r: 19 }), svg('circle', { r: 11, fill: '#e9f0ee' }), svg('path', { d: ICONS.turn, transform: 'translate(-7 -7) scale(.58)', fill: 'none', stroke: '#10222d', 'stroke-width': 2.6 }));
turner.addEventListener('pointerdown', e => grab(e, 'turn'));
const tags = svg('g');
M.append(ghost, box, ...arrows, turner, tags);

const hide = (e, on) => { e.style.display = on ? 'none' : ''; };
const move = (g, x, y) => g.setAttribute('transform', `translate(${x.toFixed(1)} ${y.toFixed(1)})`);
function selAt() {
  const s = S.sel;
  if (!s) return null;
  if (s.type === 'body') { const v = app.body(s.i); return v ? at3(v, F.pos) : null; }
  if (s.type === 'tap') return at3(app.taps(), s.i * 10 + 2);
  if (s.type === 'drain') return at3(app.drains(), s.i * 4);
  return S.probes[s.i];
}
function putSel(p) {
  const s = S.sel;
  if (s.type === 'body') app.place_body(s.i, ...inside(p, roomBox(app.body(s.i))));
  else if (s.type === 'tap') { const t = [...app.taps()]; inside(p, [.04, .06, .04]).forEach((x, k) => { t[s.i * 10 + 2 + k] = x; }); app.set_taps(new Float32Array(t)); }
  else if (s.type === 'drain') { const t = [...app.drains()]; inside(p).forEach((x, k) => { t[s.i * 4 + k] = x; }); app.set_drains(new Float32Array(t)); }
  else { S.probes[s.i] = inside(p, [.02, .02, .02]); app.set_probes(new Float32Array(S.probes.flat())); }
}
let pull = null;
function grab(e, what, k) {
  if (!S.sel) return;
  e.stopPropagation(); e.preventDefault();
  remember();
  const p = selAt();
  pull = { what, k, p, last: [e.clientX, e.clientY], from: k != null ? along(at(e), p, AX[k][1]) : 0 };
  e.currentTarget.setPointerCapture(e.pointerId);
  const g = e.currentTarget;
  g.onpointermove = e => {
    if (what === 'move') { const t = along(at(e), pull.p, AX[k][1]); pull.to = add3(pull.p, AX[k][1], t - pull.from); putSel(pull.to); return; }
    const dx = e.clientX - pull.last[0], dy = e.clientY - pull.last[1], r = app.ray(0, 0), side = [-r[5], 0, r[3]], l = Math.hypot(...side) || 1;
    pull.last = [e.clientX, e.clientY];
    app.turn_body(S.sel.i, 0, 1, 0, dx * .011);
    app.turn_body(S.sel.i, side[0] / l, 0, side[2] / l, dy * .011);
  };
  g.onpointerup = g.onpointercancel = () => { g.onpointermove = null; pull = null; };
}
// How far along a line through p the pointer is.
function along([x, y], p, d) {
  const r = app.ray(x, y), o = at3(r, 0), u = at3(r, 3), w = add3(p, o, -1);
  const b = dot3(d, u), den = 1 - b * b;
  return Math.abs(den) < 1e-4 ? 0 : (b * dot3(u, w) - dot3(d, w)) / den;
}
// Clicking a mark selects it, whatever the tool.
function pickMark() { /* tags have handlers of their own */ }

const EDGES = [[0, 1], [1, 3], [3, 2], [2, 0], [4, 5], [5, 7], [7, 6], [6, 4], [0, 4], [1, 5], [2, 6], [3, 7]];
let tagKey = '';
function drawMarks() {
  const p = selAt(), locked = fixed(S.sel);
  hide(box, true); hide(turner, true); arrows.forEach(a => hide(a, true)); hide(ghost, true);
  if (p) {
    let top = p;
    if (S.sel.type === 'body') {
      const v = app.body(S.sel.i), e = ownBox(v), q = quat(at3(v, F.turn));
      const c = [...Array(8)].map((_, n) => onScreen(add3(p, spin3(q, [n & 1 ? e[0] : -e[0], n & 2 ? e[1] : -e[1], n & 4 ? e[2] : -e[2]]))));
      if (c.every(x => x[2] > .1)) { box.setAttribute('d', EDGES.map(([a, b]) => `M${c[a][0].toFixed(1)} ${c[a][1].toFixed(1)}L${c[b][0].toFixed(1)} ${c[b][1].toFixed(1)}`).join('')); hide(box, false); }
      top = add3(p, [0, roomBox(v)[1], 0]);
      const t = onScreen(top);
      if (!locked && t[2] > .1) { hide(turner, false); move(turner, t[0] + 34, t[1] - 26); }
    }
    if (!locked) {
      const o = onScreen(p), len = clamp(o[2] * .075, .1, .5) + (S.sel.type === 'body' ? Math.max(...roomBox(app.body(S.sel.i))) : .05);
      arrows.forEach((g, k) => {
        const q = onScreen(add3(p, AX[k][1], len));
        if (q[2] < .1) return;
        hide(g, false);
        const l = g.firstChild;
        l.setAttribute('x1', o[0]); l.setAttribute('y1', o[1]); l.setAttribute('x2', q[0]); l.setAttribute('y2', q[1]);
        for (const c of g.querySelectorAll('circle')) { c.setAttribute('cx', q[0]); c.setAttribute('cy', q[1]); }
      });
    }
  }
  // Where a click would land.
  if ((over || hold?.pour) && ['pour', 'add', 'tap', 'drain', 'probe'].includes(S.tool) && mode !== 'orbit') {
    const hit = pointed();
    if (hit) {
      const r = S.tool === 'pour' ? S.pour.width : S.tool === 'drain' ? .1 : .09;
      const ring = y => [...Array(25)].map((_, n) => onScreen([hit.p[0] + r * Math.cos(n * Math.PI / 12), y, hit.p[2] + r * Math.sin(n * Math.PI / 12)]));
      const line = c => 'M' + c.map(x => `${x[0].toFixed(1)} ${x[1].toFixed(1)}`).join('L');
      let d = line(ring(hit.p[1] + .01));
      if (S.tool === 'pour') { const y = Math.min(hit.p[1] + .55, S.room[1] - .15), a = onScreen([hit.p[0], y, hit.p[2]]), b = onScreen(hit.p); d += line(ring(y)) + `M${a[0].toFixed(1)} ${a[1].toFixed(1)}L${b[0].toFixed(1)} ${b[1].toFixed(1)}`; }
      ghost.setAttribute('d', d); ghost.setAttribute('stroke', S.tool === 'pour' ? KINDS[S.pour.kind].color : '#57d3dc'); hide(ghost, false);
    }
  }
  // Taps, drains and probes always show.
  const taps = app.taps(), drains = app.drains(), list = [];
  for (let i = 0; i * 10 < taps.length; i++) list.push(['tap', i, at3(taps, i * 10 + 2), KINDS[taps[i * 10]].color, '']);
  for (let i = 0; i * 4 < drains.length; i++) list.push(['drain', i, at3(drains, i * 4), '#0b1722', '']);
  S.probes.forEach((q, i) => list.push(['probe', i, q, LINES[i], 'ABCD'[i]]));
  const key = list.map(t => t[0] + t[1] + t[3]).join();
  if (key !== tagKey) {
    tagKey = key;
    tags.replaceChildren(...list.map(([type, i, , c, letter]) => {
      const g = svg('g', { class: 'tag' }, svg('circle', { r: 14, fill: 'transparent' }), svg('circle', { r: type === 'probe' ? 5.5 : 6.5, fill: c, stroke: '#fff', 'stroke-width': 1.8 }));
      if (letter) { const t = svg('text', { x: 10, y: 4 }); t.textContent = letter; g.append(t); }
      g.addEventListener('pointerdown', e => { e.stopPropagation(); select({ type, i }); });
      return g;
    }));
  }
  list.forEach((t, n) => { const [x, y, z] = onScreen(t[2]); hide(tags.children[n], z < .1); if (z > .1) move(tags.children[n], x, y); });
}

// ---- keys ------------------------------------------------------------------------
addEventListener('keydown', e => {
  if (!app || e.target.matches('input:not([type=range]):not([type=checkbox]),select,textarea') || document.querySelector('dialog[open]')) return;
  const k = e.key.toLowerCase(), cmd = e.ctrlKey || e.metaKey;
  if (cmd && k === 'z') e.shiftKey ? step(1) : step(-1);
  else if (cmd && k === 'y') step(1);
  else if (cmd && k === 'd') duplicate();
  else if (cmd && k === 's') openShare();
  else if (cmd || e.altKey) return;
  else if (k === ' ') { if (e.target.matches('button')) return; play(!S.play); }
  else if (k === 'delete' || k === 'backspace') removeSel();
  else if (k === 'escape') { S.sel = null; inspect(); use('push'); }
  else if (k === '.') oneFrame();
  else if (k === 'arrowleft' || k === 'arrowright' || k === 'arrowup' || k === 'arrowdown') {
    if (e.target !== canvas && e.target !== document.body) return;
    app.orbit(k === 'arrowleft' ? .04 : k === 'arrowright' ? -.04 : 0, k === 'arrowup' ? .04 : k === 'arrowdown' ? -.04 : 0);
  } else if (k === '+' || k === '=') app.zoom(.92);
  else if (k === '-') app.zoom(1.08);
  else { const t = Object.values(tools).find(t => t.key === k); if (!t) return; use(t.id); }
  e.preventDefault();
});
const grip = on => $('sidegrip').setAttribute('aria-expanded', on);
$('sidegrip').onclick = () => { if (innerWidth <= 760) grip($('sidegrip').getAttribute('aria-expanded') !== 'true'); };
