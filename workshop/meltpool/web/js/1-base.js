// ---- small helpers and the things the Studio knows by name ---------------
// All files in this folder are joined in order into one script by pack.mjs, so
// they share one scope.

const $ = id => document.getElementById(id);
const make = (tag, props = {}, ...kids) => {
  const e = document.createElement(tag);
  for (const [k, v] of Object.entries(props)) {
    if (k in e && k !== 'list') e[k] = v; else e.setAttribute(k, v);
  }
  e.append(...kids.filter(k => k != null));
  return e;
};
const svg = (tag, props = {}, ...kids) => {
  const e = document.createElementNS('http://www.w3.org/2000/svg', tag);
  for (const [k, v] of Object.entries(props)) e.setAttribute(k, v);
  e.append(...kids);
  return e;
};
const clamp = (x, a, b) => Math.min(b, Math.max(a, x));
const store = {
  get(k, or) { try { return JSON.parse(localStorage.getItem('meltpool-' + k)) ?? or; } catch { return or; } },
  set(k, v) { try { localStorage.setItem('meltpool-' + k, JSON.stringify(v)); } catch { /* private window */ } },
};

const ICONS = {
  select: 'M5 3l13 8-6 1.4L9 19z',
  push: 'M4 12h12M11 6l6 6-6 6M20.5 5v14',
  pour: 'M6 4h9l-1.5 9h-6zM15 6c3 0 3 5-.8 5M10.5 16v1M10.5 20v1',
  add: 'M12 5v14M5 12h14',
  heat: 'M12 3c1 4 5 5.5 5 10.5A5 5 0 0 1 7 14c0-2 1-3 2-4 .3 1.400 1 2 2 2.300C10.500 9 10.500 6 12 3z',
  freeze: 'M12 3v18M4.200 7.500l15.600 9M19.800 7.500l-15.600 9M12 6l-2-2M12 6l2-2M12 18l-2 2M12 18l2 2',
  cut: 'M4 20L20 4l.5 5L9 20zM4 20h5',
  erase: 'M8 19l-4-4L14 5l6 6-8 8zM9 10l6 6M12 19h8',
  tap: 'M4 8h9a4 4 0 0 1 4 4v2M4 13h7M8 8V5M5.500 5h5M17 17v1M17 21v.500',
  drain: 'M4 8c0 6 3.500 9 8 9s8-3 8-9M12 20v1.500M7 8h10M9.500 11h5',
  probe: 'M10 13.500V5a2 2 0 1 1 4 0v8.500a4 4 0 1 1-4 0zM12 9v7',
  undo: 'M8 5L4 9l4 4M4 9h10a5.500 5.500 0 0 1 0 11h-3',
  redo: 'M16 5l4 4-4 4M20 9H10a5.500 5.500 0 0 0 0 11h3',
  play: 'M7 4l12 8-12 8z',
  pause: 'M8 5v14M16 5v14',
  share: 'M12 15V4M8 8l4-4 4 4M5 12v8h14v-8',
  gear: 'M4 7h9M17 7h3M4 17h3M11 17h9M15 5v4M9 15v4',
  flag: 'M6 21V4M6 5h12l-3 4 3 4H6',
  sound: 'M4 10v4h4l5 4V6L8 10zM16 9.500a4 4 0 0 1 0 5M18.500 7a8 8 0 0 1 0 10',
  mute: 'M4 10v4h4l5 4V6L8 10zM17 10l4 4M21 10l-4 4',
  link: 'M10 14a4 4 0 0 0 6 .5l3-3a4 4 0 0 0-6-6l-1 1M14 10a4 4 0 0 0-6-.5l-3 3a4 4 0 0 0 6 6l1-1',
  save: 'M12 4v11M8 11l4 4 4-4M5 20h14',
  open: 'M3 19V6h6l2 2h8v3M3 19l3-8h15l-3 8z',
  film: 'M4 6h11v12H4zM15 10l5-3v10l-5-3',
  photo: 'M4 7h4l1.500-2h5L16 7h4v12H4zM12 16.500a3.500 3.500 0 1 0 0-7 3.500 3.500 0 0 0 0 7z',
  done: 'M5 12.500l4.500 4.500L19 7',
  turn: 'M19 8a8 8 0 1 0 1 6M20 4v5h-5',
};
const icon = name => {
  const s = svg('svg', { viewBox: '0 0 24 24', 'aria-hidden': 'true' });
  s.append(svg('path', { d: ICONS[name] }));
  return s;
};
const dress = root => root.querySelectorAll('[data-icon]').forEach(b => {
  b.querySelector('svg')?.remove();
  b.prepend(icon(b.dataset.icon));
});

// Materials, by the engine's number. Heat goes up to where each still makes
// sense.
const KINDS = [
  { id: 0, name: 'Water', color: '#57d3dc', temp: 20, lo: 1, hi: 99 },
  { id: 1, name: 'Ice', color: '#cfeef7', temp: -12, lo: -60, hi: -1 },
  { id: 2, name: 'Sand', color: '#d8b47a', temp: 20, lo: 0, hi: 400 },
  { id: 3, name: 'Jelly', color: '#d93a55', temp: 20, lo: 5, hi: 80 },
  { id: 4, name: 'Oil', color: '#e5b52a', temp: 20, lo: 0, hi: 320 },
  { id: 5, name: 'Honey', color: '#c56a10', temp: 20, lo: 5, hi: 90 },
  { id: 6, name: 'Lava', color: '#ff5a1f', temp: 1180, lo: 1060, hi: 1300 },
  { id: 7, name: 'Rock', color: '#847b74', temp: 20, lo: 0, hi: 1000 },
];
const POURS = [0, 6, 4, 5, 2, 3, 1, 7];

// What rigid things are made of.
const STUFF = {
  Cork: { rho: .22, cap: .45, ex: 0, look: 2, color: [.72, .54, .36] },
  Wood: { rho: .55, cap: .4, ex: 0, look: 2, color: [.62, .40, .20] },
  Plastic: { rho: .95, cap: .35, ex: 0, look: 0, color: [.80, .20, .13] },
  Stone: { rho: 2.5, cap: .2, ex: .35, look: 3, color: [.44, .43, .41] },
  Steel: { rho: 7.85, cap: .117, ex: 1, look: 1, color: [.42, .43, .45] },
};
const stuffOf = v => Object.entries(STUFF).find(([, s]) => s.look === v[F.look] && s.ex === +v[F.ex].toFixed(2) && Math.abs(s.color[0] - v[F.color]) < .02)?.[0];

// A body is a row of numbers; the engine's side of this is in crates/web.
const F = { shape: 0, a: 1, b: 2, c: 3, pos: 4, turn: 7, vel: 10, rho: 13, temp: 14, cap: 15, ex: 16, color: 17, look: 20, hold: 21, at: 22, axis: 25, mate: 28, motor: 29, torque: 30, wind: 31, fuel: 32, burn: 33 };
const ROW = 34;
const SHAPES = ['', 'Ball', 'Box', 'Ring', 'Cylinder', 'Wheel', 'Propeller', 'Basin', 'Pipe', 'Fan'];
// What the three measures are called, per shape.
const MEASURES = [[], ['Radius'], ['Width', 'Height', 'Depth'], ['Radius', 'Thickness'], ['Radius', 'Length'], ['Radius', 'Width'], ['Radius', 'Blade'], ['Width', 'Height', 'Depth'], ['Radius', 'Length'], ['Radius', 'Depth']];
const HALVED = [[], [0], [1, 1, 1], [0, 0], [0, 1], [0, 1], [0, 1], [1, 1, 1], [0, 1], [0, 1]];

const body = (shape, dims, stuff, more = {}) => {
  const v = new Array(ROW).fill(0), s = STUFF[stuff];
  v[F.shape] = shape;
  dims.forEach((d, i) => { v[1 + i] = d; });
  v[F.rho] = s.rho; v[F.temp] = 20; v[F.cap] = s.cap; v[F.ex] = s.ex; v[F.look] = s.look;
  s.color.forEach((c, i) => { v[F.color + i] = c; });
  v[F.axis + 1] = 1; v[F.mate] = -1; v[F.fuel] = 1;
  for (const [k, x] of Object.entries(more)) {
    if (Array.isArray(x)) x.forEach((y, i) => { v[F[k] + i] = y; }); else v[F[k]] = x;
  }
  return v;
};

// ---- vectors -------------------------------------------------------------
const add3 = (a, b, k = 1) => [a[0] + b[0] * k, a[1] + b[1] * k, a[2] + b[2] * k];
const dot3 = (a, b) => a[0] * b[0] + a[1] * b[1] + a[2] * b[2];
const cross3 = (a, b) => [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]];
const quat = t => {
  const a = Math.hypot(...t), s = a > 1e-6 ? Math.sin(a / 2) / a : .5;
  return [t[0] * s, t[1] * s, t[2] * s, Math.cos(a / 2)];
};
const spin3 = (q, v) => {
  const u = [q[0], q[1], q[2]], t = cross3(u, v).map(x => 2 * x), c = cross3(u, t);
  return [v[0] + q[3] * t[0] + c[0], v[1] + q[3] * t[1] + c[1], v[2] + q[3] * t[2] + c[2]];
};
const at3 = (v, i) => [v[i], v[i + 1], v[i + 2]];
// Half the size of the box around a body, on its own axes and then the room's.
const ownBox = ([s, a, b, c]) => ({ 1: [a, a, a], 2: [a, b, c], 3: [a + b, b, a + b], 5: [a, b + .02, a], 6: [a, Math.max(1.1 * b, .38 * a), a], 7: [a, b, c] }[s] ?? [a, b, a]);
const roomBox = v => {
  const e = ownBox(v), q = quat(at3(v, F.turn));
  const ax = [[1, 0, 0], [0, 1, 0], [0, 0, 1]].map(k => spin3(q, k));
  return [0, 1, 2].map(k => Math.abs(ax[0][k]) * e[0] + Math.abs(ax[1][k]) * e[1] + Math.abs(ax[2][k]) * e[2]);
};

// ---- things to add ---------------------------------------------------------
// Each gives rows of bodies around the point [0, 0, 0] at their foot, with
// mates numbered from the first of them, or a block of material.
const Q = Math.PI / 2;
const hinge = (at, axis, more = {}) => ({ hold: 2, at, axis, ...more });
const CATALOG = [
  ['Things', [
    ['Ball', () => [body(1, [.16], 'Steel')]],
    ['Red-hot ball', () => [body(1, [.18], 'Steel', { temp: 1050 })]],
    ['Crate', () => [body(2, [.17, .17, .17], 'Wood')]],
    ['Plank', () => [body(2, [.48, .03, .11], 'Wood')]],
    ['Log', () => [body(4, [.07, .36], 'Wood', { turn: [0, 0, Q] })]],
    ['Barrel', () => [body(4, [.16, .22], 'Wood')]],
    ['Ring', () => [body(3, [.22, .07], 'Plastic', { rho: .18, color: [.86, .2, .12] })]],
    ['Basin', () => [body(7, [.36, .16, .26], 'Wood', { rho: .5 })]],
    ['Steel pot', () => [body(7, [.24, .17, .24], 'Steel')]],
    ['Pipe', () => [body(8, [.17, .34], 'Steel', { turn: [0, 0, Q] })]],
  ]],
  ['Machines', [
    ['Motor wheel', () => [body(5, [.32, .11], 'Wood', { turn: [Q, 0, 0], ...hinge([0, .34, 0], [0, 0, 1], { motor: -5, torque: 25 }) })]],
    ['Water wheel', () => [body(5, [.42, .16], 'Wood', { turn: [Q, 0, 0], ...hinge([0, .44, 0], [0, 0, 1]) })]],
    ['Propeller', () => [body(6, [.26, .09], 'Steel', { turn: [0, 0, -Q], ...hinge([0, .28, 0], [1, 0, 0], { motor: 18, torque: 30 }) })]],
    ['Fan', () => [body(9, [.34, .1], 'Plastic', { rho: 1, color: [.16, .30, .36], turn: [0, 0, -Q], hold: 1, wind: 7 })]],
    ['Seesaw', () => [
      body(2, [.62, .025, .12], 'Wood', { pos: [0, .27, 0], ...hinge([0, .245, 0], [0, 0, 1]) }),
      body(2, [.05, .115, .12], 'Stone', { pos: [0, .115, 0], hold: 1 }),
    ]],
    ['Paddle boat', () => [
      body(7, [.44, .16, .23], 'Wood', { rho: .45, pos: [0, .16, 0] }),
      ...[-1, 1].map(s => body(5, [.23, .06], 'Wood', { rho: .4, color: [.62, .16, .1], pos: [0, .24, s * .36], turn: [Q, 0, 0], ...hinge([0, .24, s * .36], [0, 0, 1], { mate: 0, motor: -7, torque: 14 }) })),
    ]],
    ['Sail raft', () => [
      body(2, [.32, .06, .23], 'Wood', { rho: .35, pos: [0, .06, 0] }),
      body(2, [.02, .28, .22], 'Plastic', { rho: .12, color: [.86, .83, .74], pos: [0, .42, 0], hold: 3, mate: 0 }),
    ]],
  ]],
  ['Building', [
    ['Wall', () => [body(2, [.55, .32, .06], 'Stone', { hold: 1 })]],
    ['Ramp', () => [body(2, [.6, .04, .28], 'Stone', { hold: 1, turn: [0, 0, .38] })]],
    ['Post', () => [body(2, [.07, .42, .07], 'Stone', { hold: 1 })]],
    ['Trough', () => [body(7, [.5, .1, .17], 'Stone', { hold: 1 })]],
    ['Tower', () => [0, 1, 2, 3].map(i => body(2, [.15, .15, .15], 'Wood', { pos: [0, .15 + i * .302, 0] }))],
    ['Log stack', () => [0, 1, 2].flatMap(i => [-1, 1].map(s => {
      const odd = i % 2, o = s * .19;
      return body(2, [.36, .05, .05], 'Wood', { rho: .45, pos: [o * odd, .05 + i * .102, o * (1 - odd)], turn: [0, odd * Q, 0] });
    }))],
  ]],
  ['Blocks', [
    ['Ice block', () => ({ kind: 1, half: [.3, .16, .24] })],
    ['Rock', () => ({ kind: 7, half: [.22, .16, .2] })],
    ['Jelly cube', () => ({ kind: 3, half: [.2, .2, .2] })],
    ['Sand pile', () => ({ kind: 2, half: [.24, .2, .24] })],
    ['Lava', () => ({ kind: 6, half: [.2, .16, .2] })],
    ['Water', () => ({ kind: 0, half: [.3, .22, .3] })],
  ]],
];

const SCENES = [
  ['quench', 'Hot ball on ice', 'A steel ball at 1,050 °C drops on floating ice.'],
  ['lava', 'Lava', 'Lava falls in a pool and turns to rock from the outside in.'],
  ['bonfire', 'Bonfire', 'A red-hot ball lights a stack of logs. Pour water on it, or leave it.'],
  ['mill', 'Water wheel', 'A tap turns a wheel, and a drain takes the water away.'],
  ['boat', 'Paddle boat', 'Two motors drive two wheels. Select one to change its speed.'],
  ['layers', 'Oil, water, honey', 'They sort themselves out by weight. Each ball stops where it belongs.'],
  ['wind', 'Wind', 'A fan pushes a raft along by its sail.'],
  ['flood', 'Flood', 'A wall of water against crates and sand.'],
  ['floaters', 'What floats', 'Crates 12, 35, 60 and 85% as heavy as water sink in by that much.'],
  ['materials', 'Four materials', 'The same ball on water, ice, sand and jelly.'],
  ['empty', 'Empty tank', 'Nothing here yet. Add and pour what you like.'],
];
// Cell sizes in metres, coarse to fine.
const SIZES = [.12, .1, .075, .06, .05, .04, .0333, .025];
const inWords = n => n >= 1e6 ? (n / 1e6).toFixed(1) + ' million' : Math.round(n / 1000) + ' thousand';

// ---- state -----------------------------------------------------------------
const canvas = $('pool');
const S = {
  play: true, tempo: 1, tool: 'push', sel: null, size: 1, scene: 0, name: '',
  pour: { kind: 0, temp: 20, width: .1 }, add: 'Crate', reach: .22, tap: { kind: 0, temp: 20, speed: 1.4, width: .08 },
  probes: [], kit: null, lamp: 1, room: [], T: null, start: null, base: null, night: false,
};
let app;
