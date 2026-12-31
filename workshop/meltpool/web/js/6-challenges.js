// ---- challenges ------------------------------------------------------------------
//
// Each builds a tank, opens some of the tools and watches one number. `at` says
// how far along it is, from 0 to 1; at 1 for `long` seconds it is won.

const W = 3.6, D = 2, SUM = (T, k) => T[k] * 1000 * SIZES[S.size] ** 3;
const bodyOf = (B, i) => B.subarray(i * ROW, i * ROW + ROW);
const solidMap = blocks => {
  // A map of 10 cm cubes from boxes of material: [kind, temperature, from, to].
  const n = [36, 24, 20], total = n[0] * n[1] * n[2], m = new Uint8Array(3 + 2 * total);
  m.set(n);
  for (const [kind, temp, lo, hi] of blocks) for (let z = 0; z < n[2]; z++) for (let y = 0; y < n[1]; y++) for (let x = 0; x < n[0]; x++) {
    const c = [x, y, z], i = x + n[0] * (y + n[1] * z);
    if (c.some((q, k) => q + .5 < lo[k] * 10 || q + .5 > hi[k] * 10)) continue;
    m[3 + i] = kind | 240; m[3 + total + i] = Math.round(Math.sqrt((temp + 50) / 1400) * 255);
  }
  return m;
};
const place = (v, x, y, z) => { v[F.pos] = x; v[F.pos + 1] = y; v[F.pos + 2] = z; return v; };
const pool = (level, temp = 20) => [0, temp, [0, 0, 0], [W, level, D]];

const CHALLENGES = [
  {
    id: 'float', name: 'Raise the steel ball', say: 'It weighs eight times as much as water. Get it 30 cm off the floor and keep it there for 3 seconds.',
    tools: ['select', 'push', 'freeze', 'heat', 'pour'], pour: [2, 1], long: 3,
    build: () => ({ blocks: [pool(1, 2)], bodies: [place(body(1, [.06], 'Steel', { hold: 0, temp: 2 }), 1.8, .065, 1)] }),
    // Grabbing it does not count.
    at: (T, B) => (hold?.pull || (mode === 'tool' && S.tool === 'push')) ? 0 : clamp((bodyOf(B, 0)[F.pos + 1] - .06) / .3, 0, 1),
    tip: 'Ice floats, and holds on to what is frozen into it. Point the cold at the ball.',
  },
  {
    id: 'bath', name: 'Run a bath', say: 'Warm the whole pool to 40 °C without boiling any of it. More than 2 kg of steam and it is over.',
    tools: ['select', 'push', 'heat', 'pour', 'add'], pour: [0, 6], add: ['Red-hot ball'], long: 1,
    build: () => ({ blocks: [pool(.6, 18)], bodies: [] }),
    at: (T, B, m) => { m.steam = (m.steam ?? 0) + Math.max(SUM(T, 8) - (m.had ?? 0), 0); m.had = SUM(T, 8); if (m.steam > 2) return -1; return clamp((T[9] - 18) / 22, 0, 1); },
    lost: 'Too much steam. Heat it more gently, or spread the heat around.',
    tip: 'Hot steel boils the water it touches. A gentle flame, kept moving, does not.',
  },
  {
    id: 'far', name: 'Light the far crate', say: 'The crate across the water has to burn. The flame tool is not yours today.',
    tools: ['select', 'push', 'add', 'pour'], pour: [4], add: ['Plank', 'Log', 'Fan', 'Crate'], long: 1.5, night: true,
    build: () => ({
      blocks: [pool(.3, 20)],
      bodies: [
        place(body(2, [.16, .16, .16], 'Wood'), 3.05, .62, 1), place(body(2, [.3, .23, .3], 'Stone', { hold: 1 }), 3.05, .23, 1),
        place(body(2, [.4, .23, .4], 'Stone', { hold: 1 }), .6, .23, 1), place(body(1, [.14], 'Steel', { temp: 1150 }), .6, .61, 1),
        ...[-1, 1].map(s => place(body(2, [.3, .05, .05], 'Wood', { rho: .45 }), .6, .52, 1 + s * .21)),
        ...[-1, 1].map(s => place(body(2, [.05, .05, .3], 'Wood', { rho: .45 }), .6 + s * .21, .625, 1)),
      ],
    }),
    at: (T, B) => clamp(bodyOf(B, 0)[F.burn] / .25, 0, 1),
    tip: 'Oil floats, and burns when it is hot enough. So do rafts of planks.',
  },
  {
    id: 'mill', name: 'Turn the mill', say: 'Get the wheel up to 40 turns a minute and hold it for 4 seconds.',
    tools: ['select', 'push', 'pour', 'tap', 'drain', 'add'], pour: [0, 2, 5], add: ['Ramp', 'Trough', 'Wall', 'Plank'], long: 4,
    build: () => ({
      blocks: [pool(.2, 18)],
      bodies: [place(body(5, [.5, .18], 'Wood', { turn: [Q, 0, 0], ...hinge([1.8, .95, 1], [0, 0, 1]) }), 1.8, .95, 1), ...[-1, 1].map(s => place(body(2, [.06, .5, .06], 'Stone', { hold: 1 }), 1.8, .5, 1 + s * .3))],
    }),
    at: () => (mode === 'tool' && S.tool === 'push') ? 0 : clamp(app.spin_of(0) / 4.19, 0, 1),
    tip: 'Pour on one side only, and let the water leave at the bottom.',
  },
  {
    id: 'island', name: 'Make an island', say: 'Build land out of lava: rock 45 cm high in the middle of the pool, set hard.',
    tools: ['select', 'pour', 'freeze', 'add'], pour: [6], add: ['Wall', 'Pipe'], long: 2,
    build: () => ({ blocks: [pool(.2, 12)], bodies: [], probes: [[1.8, .2, 1]] }),
    at: (T, B) => { const top = T[22]; const x = clamp((top - .2) / .25, 0, 1); return T[7] > T[6] * .6 ? x : Math.min(x, .9); },
    tip: 'Lava spreads less as it cools. Pour a little, wait for the crust, pour again. Walls help.',
  },
  {
    id: 'fire', name: 'Save the tower', say: 'It is on fire. Put it out before a third of it is gone.',
    tools: ['select', 'push', 'pour', 'tap', 'freeze', 'add'], pour: [0, 2, 1], add: ['Fan'], long: 2, night: true,
    build: () => ({
      blocks: [pool(.1, 15)],
      bodies: [
        place(body(1, [.10], 'Steel', { temp: 1100 }), 1.8, .16, 1),
        ...[0, 1, 2, 3].flatMap(i => [-1, 1].map(s => { const odd = i % 2, o = s * .19; return place(body(2, [.32, .05, .05], 'Wood', { rho: .45, turn: [0, odd * Q, 0] }), 1.8 + o * odd, .052 + i * .102, 1 + o * (1 - odd)); })),
        place(body(2, [.17, .17, .17], 'Wood'), 1.8, .66, 1),
      ],
    }),
    at: (T, B, m) => {
      let left = 0, burn = 0, n = 0;
      for (let i = 1; i < 10; i++) { const v = bodyOf(B, i); left += v[F.fuel]; burn += v[F.burn]; n++; }
      left /= n; burn /= n;
      if (burn > .12) m.lit = true;
      if (left < .667) return -1;
      return m.lit ? clamp(1 - (burn - .05) / .15, 0, 1) : 0;
    },
    lost: 'A third of it has burnt. Be quicker, or take the ball away first.',
    tip: 'Wet wood does not burn until it has dried. The ball underneath lights it again and again.',
  },
];

let goal = null;
function listChallenges() {
  const done = store.get('done', []);
  $('chals').replaceChildren(...CHALLENGES.map(c => {
    const b = make('button', { type: 'button', className: done.includes(c.id) ? 'done' : '' }, icon(done.includes(c.id) ? 'done' : 'flag'), make('span', { textContent: c.name }), make('small', { textContent: c.say }));
    b.onclick = () => { $('challenges').close(); begin(c, true); };
    return make('li', {}, b);
  }));
  $('challenges').showModal();
}
$('tochallenges').onclick = listChallenges;
function begin(c, first) {
  const { blocks, bodies, probes = [] } = c.build();
  if (first && !goal) remember();
  openWorld({ head: { name: c.name, room: [W, 2.4, D, 9.81, 20, 60, 1, 9], bodies: bodies.flat(), taps: [], drains: [], probes, lamp: c.night ? .16 : 1 }, map: solidMap(blocks) }, false);
  S.kit = c;
  goal = { c, held: 0, age: 0, m: {} };
  $('goal').classList.remove('won'); $('goal').hidden = false;
  $('goalname').textContent = c.name; $('goalsay').textContent = c.say; $('goalbar').value = 0;
  for (const t of Object.values(tools)) t.b.hidden = !c.tools.includes(t.id);
  use(c.tools.find(t => t !== 'select')); inspect(); play(true);
}
function leave() {
  if (!goal) return;
  goal = null; S.kit = null;
  $('goal').hidden = true;
  for (const t of Object.values(tools)) t.b.hidden = false;
  use('push'); inspect();
}
$('goalstop').onclick = () => { leave(); load(0); };
$('goalagain').onclick = () => begin(goal.c, false);
// `dt` is the time that passed in the tank since the last look.
function judge(T, B, dt) {
  if (!goal || goal.over || !dt) return;
  goal.age += dt;
  if (goal.age < .6) return;
  const x = goal.c.at(T, B, goal.m);
  if (x < 0) { goal.over = true; $('goalsay').textContent = goal.c.lost + ' Start over?'; $('goalbar').value = 0; return; }
  goal.held = x >= 1 ? goal.held + dt : 0;
  $('goalbar').value = x * .7 + Math.min(goal.held / goal.c.long, 1) * .3;
  if (goal.age > 45 && !goal.told) { goal.told = true; hint('A hint: ' + goal.c.tip); }
  if (goal.held < goal.c.long) return;
  goal.over = true;
  const done = store.get('done', []);
  if (!done.includes(goal.c.id)) store.set('done', [...done, goal.c.id]);
  $('goal').classList.add('won');
  $('goalsay').textContent = `Done in ${Math.round(goal.age)} seconds.` + (new Set([...done, goal.c.id]).size === CHALLENGES.length ? ' That was the last one. All six are yours.' : ' Pick another, or carry on here with every tool.');
  $('goalbar').value = 1;
  S.kit = null;
  for (const t of Object.values(tools)) t.b.hidden = false;
  inspect();
  if (A?.c.state === 'running') [523, 659, 784].forEach((f, i) => setTimeout(() => knock(f, .16, .6), i * 130));
}
