// ---- the panels: sliders, inspector, readings -----------------------------

let toastTimer = 0;
function say(text, ms = 3200) {
  $('toast').textContent = text; $('toast').hidden = false;
  clearTimeout(toastTimer); toastTimer = setTimeout(() => { $('toast').hidden = true; }, ms);
}
const hint = text => { $('hint').textContent = text; };

// A slider with its value beside its name. `go` runs while it moves, `end`
// when it is let go; the world is marked for undo as it is first touched.
function slider(name, { min, max, step = .01, value, show = x => x, go, end, log = false, mark = true }) {
  const to = x => log ? Math.log(x) : x, from = x => log ? Math.exp(x) : x;
  const out = make('output', { textContent: show(value) });
  const input = make('input', { type: 'range', min: to(min), max: to(max), step: log ? 'any' : step, value: to(clamp(value, min, max)) });
  let fresh = true;
  input.oninput = () => {
    if (fresh && mark) remember();
    fresh = false;
    const x = from(+input.value);
    out.textContent = show(x);
    go?.(x);
  };
  input.onchange = () => { fresh = true; end?.(from(+input.value)); };
  const row = make('label', { className: 'row' }, name, out, input);
  row.put = x => { if (document.activeElement !== input) { input.value = to(clamp(x, min, max)); out.textContent = show(x); } };
  return row;
}
const check = (name, on, go) => {
  const box = make('input', { type: 'checkbox', checked: on });
  box.onchange = () => go(box.checked);
  return make('label', { className: 'tick' }, box, name);
};
const choice = (list, on, go, cls = 'tiles three') => {
  const all = list.map(([key, name]) => {
    const b = make('button', { type: 'button', textContent: name });
    b.setAttribute('aria-pressed', key === on);
    b.onclick = () => { all.forEach(o => o.setAttribute('aria-pressed', o === b)); go(key); };
    return b;
  });
  return make('div', { className: cls }, ...all);
};
const cm = x => (x * 100).toFixed(x < .1 ? 1 : 0) + ' cm';
const metres = x => x.toFixed(2) + ' m';
const degrees = x => Math.round(x).toLocaleString('en') + ' °C';

// ---- the inspector ----------------------------------------------------------
let watch = [];   // functions that keep what is shown up to date

function inspect() {
  const box = $('sidebody'), s = S.sel;
  watch = [];
  box.textContent = '';
  if (s?.type === 'body' && !app.body(s.i)) S.sel = null;
  const locked = S.kit && !S.kit.edit;
  if (!S.sel) { $('sidetitle').textContent = locked ? 'Readings' : 'Room'; if (!locked) box.append(...roomPanel()); box.append(...readPanel()); }
  else if (s.type === 'body') bodyPanel(s.i, box);
  else if (s.type === 'tap') tapPanel(s.i, box);
  else if (s.type === 'drain') drainPanel(s.i, box);
  else probePanel(s.i, box);
}
// The engine keeps the world itself; what only the page knows is kept here,
// step for step beside it.
const kept = { past: [], next: [] };
const mine = () => ({ probes: S.probes.map(p => [...p]), name: S.name, scene: S.scene, lamp: S.lamp, size: S.size });
function remember() {
  app.mark(matchMedia('(max-width:760px)').matches ? 90 : 400);
  kept.past.push(mine()); kept.next = [];
  kept.past.splice(0, kept.past.length - app.steps()[0]);
  steps();
}
const steps = () => { const [a, b] = app.steps(); $('undo').disabled = !a; $('redo').disabled = !b; };

function bodyPanel(i, box) {
  let v = [...app.body(i)];
  const shape = v[F.shape], held = v[F.hold], locked = S.kit && !S.kit.edit;
  $('sidetitle').textContent = v[F.wind] ? 'Fan' : SHAPES[shape];
  // Only what changes is sent, on top of how it is by now.
  const change = edit => { v = [...app.body(i)]; edit(v); app.change_body(i, new Float32Array(v)); };
  const floats = make('p', { className: 'say' });
  const tell = () => {
    const now = app.body(i);
    if (!now) return;
    const share = now[F.rho] * (now[F.fuel] >= 0 ? .25 + .75 * now[F.fuel] : 1);
    const lines = [now[F.hold] === 1 ? 'Held in place.' : share < .97 ? `Floats with ${Math.round(share * 100)}% under water.` : share < 1.03 ? 'Hangs in water, neither up nor down.' : 'Sinks in water.'];
    if (now[F.look] === 2 && now[F.fuel] < .995) lines.push(`${Math.round((1 - now[F.fuel]) * 100)}% burnt${now[F.burn] > .02 ? ', burning' : ''}.`);
    floats.textContent = lines.join(' ');
  };
  if (!locked) {
    box.append(make('h3', { textContent: 'Made of' }), choice(Object.keys(STUFF).map(k => [k, k]), stuffOf(v), k => {
      remember();
      const s = STUFF[k];
      change(v => { v[F.rho] = s.rho; v[F.cap] = s.cap; v[F.ex] = s.ex; v[F.look] = s.look; s.color.forEach((c, n) => { v[F.color + n] = c; }); if (v[F.temp] > 200 && !s.ex) v[F.temp] = 20; });
      inspect();
    }));
  }
  box.append(floats);
  watch.push(tell); tell();
  if (!locked) {
    MEASURES[shape].forEach((name, k) => {
      const twice = HALVED[shape][k] ? 2 : 1;
      box.append(slider(name, { min: k === 1 && shape === 3 ? .03 : twice * .02, max: twice * (shape === 2 || shape === 7 ? 1.2 : .9), value: v[1 + k] * twice, log: true, show: cm, go: x => change(v => { v[1 + k] = x / twice; }) }));
    });
    box.append(slider('Density', { min: .05, max: 12, value: v[F.rho], log: true, show: x => x.toFixed(2) + ' × water', go: x => { change(v => { v[F.rho] = x; }); tell(); } }));
  }
  if (v[F.ex] > 0) {
    const warm = slider('Temperature', { min: -40, max: 1200, step: 1, value: v[F.temp], show: degrees, go: x => change(v => { v[F.temp] = x; }) });
    if (locked) warm.querySelector('input').disabled = true;
    watch.push(() => { const b = app.body(i); if (b) warm.put(b[F.temp]); });
    box.append(warm);
  }
  if (v[F.wind]) box.append(slider('Wind', { min: -12, max: 12, step: .5, value: v[F.wind], show: x => x.toFixed(1) + ' m/s', go: x => change(v => { v[F.wind] = x || .01; }) }));

  if (locked && held !== 2) return;
  box.append(make('h3', { textContent: 'Held by' }));
  if (!locked) {
    box.append(choice([[0, 'Nothing'], [1, 'The room'], [2, 'A hinge']], held === 3 ? 2 : held, k => {
      remember();
      change(v => {
        v[F.hold] = k; v[F.mate] = -1; v[F.torque] = 0; v[F.motor] = 0;
        for (let n = 0; n < 3; n++) v[F.at + n] = v[F.pos + n];
        if (k === 2) {
          // Round things turn about their own axis; a plank hangs by its end.
          const round = ![2, 7].includes(v[F.shape]), q = quat(at3(v, F.turn));
          const axis = round ? spin3(q, [0, 1, 0]) : [0, 0, 1];
          axis.forEach((x, n) => { v[F.axis + n] = x; });
          if (!round) { const end = spin3(q, [v[F.a] >= v[F.b] ? -v[F.a] * .92 : 0, v[F.a] >= v[F.b] ? 0 : v[F.b] * .92, 0]); end.forEach((x, n) => { v[F.at + n] += x; }); }
        }
      });
      inspect();
    }));
  }
  if (held >= 2) {
    const others = [];
    const all = app.bodies();
    for (let n = 0; n * ROW < all.length; n++) if (n !== i && all[n * ROW] && all[n * ROW + F.mate] !== i) others.push([n, `${SHAPES[all[n * ROW]]} ${n + 1}`]);
    if (!locked) {
      const pick = make('select', { className: 'on' }, make('option', { value: -1, textContent: 'the room' }), ...others.map(([n, t]) => make('option', { value: n, textContent: t })));
      pick.value = v[F.mate];
      pick.style.cssText = 'width:100%;height:36px;background:var(--raise);border:0;padding:0 8px;margin-top:4px';
      pick.setAttribute('aria-label', 'What it hangs on');
      pick.onchange = () => { remember(); change(v => { v[F.mate] = +pick.value; }); inspect(); };
      box.append(make('p', { className: 'say', textContent: held === 3 ? 'Fixed to' : 'Turns on' }), pick);
      if (v[F.mate] >= 0) box.append(check('Rigid, no turning', held === 3, on => { remember(); change(v => { v[F.hold] = on ? 3 : 2; }); inspect(); }));
      if (held === 2) {
        const now = [0, 1, 2].findIndex(k => Math.abs(v[F.axis + k]) > .9);
        box.append(make('p', { className: 'say', textContent: 'Axis' }), choice([[0, 'Left–right'], [1, 'Upright'], [2, 'Front–back']], now, k => { remember(); change(v => { for (let n = 0; n < 3; n++) v[F.axis + n] = +(n === k); }); }));
      }
    }
    if (held === 2) {
      box.append(slider('Motor', { min: -25, max: 25, step: .5, value: v[F.motor], show: x => x ? Math.round(x * 9.549) + ' rpm' : 'off', go: x => change(v => { v[F.motor] = x; if (x && !v[F.torque]) v[F.torque] = 20; if (!x) v[F.torque] = 0; }) }));
      if (!locked) box.append(slider('Strength', { min: 1, max: 400, value: v[F.torque] || 20, log: true, show: x => Math.round(x) + ' N m', go: x => change(v => { if (v[F.motor]) v[F.torque] = x; }) }));
    }
  }
  if (locked) return;
  const acts = make('div', { className: 'acts' });
  const copy = make('button', { type: 'button', textContent: 'Copy', title: 'Copy (Ctrl D)' }), gone = make('button', { type: 'button', className: 'danger', textContent: 'Delete', title: 'Delete (Del)' });
  copy.onclick = duplicate; gone.onclick = removeSel;
  acts.append(copy, gone);
  box.append(acts);
}

function kindTiles(on, go, kinds = POURS) {
  const all = kinds.map(k => {
    const dot = make('i'); dot.style.background = KINDS[k].color;
    const b = make('button', { type: 'button' }, dot, KINDS[k].name);
    b.setAttribute('aria-pressed', k === on);
    b.onclick = () => { all.forEach(o => o.setAttribute('aria-pressed', o === b)); go(k); };
    return b;
  });
  return make('div', { className: 'tiles' }, ...all);
}
function tapPanel(i, box) {
  $('sidetitle').textContent = 'Tap';
  const all = () => [...app.taps()];
  const put = (n, x) => { const t = all(); t[i * 10 + n] = x; app.set_taps(new Float32Array(t)); };
  const t = all().slice(i * 10, i * 10 + 10), k = KINDS[t[0]];
  const area = r => Math.PI * r * r * 1000;
  box.append(make('h3', { textContent: 'Pours' }), kindTiles(t[0], n => { remember(); put(0, n); put(1, KINDS[n].temp); inspect(); }, S.kit?.pour ?? POURS));
  box.append(slider('Temperature', { min: k.lo, max: k.hi, step: 1, value: t[1], show: degrees, go: x => put(1, x) }));
  box.append(slider('Width', { min: .03, max: .3, value: t[8], show: x => cm(x * 2), go: x => put(8, x) }));
  box.append(slider('Speed', { min: .1, max: 5, value: t[9], show: x => x.toFixed(1) + ' m/s', go: x => put(9, x) }));
  const flow = make('p', { className: 'say' });
  watch.push(() => { const t = all().slice(i * 10, i * 10 + 10); flow.textContent = `${(area(t[8]) * t[9]).toFixed(0)} litres a second.`; });
  const gone = make('button', { type: 'button', className: 'danger', textContent: 'Delete' });
  gone.onclick = removeSel;
  box.append(flow, make('div', { className: 'acts' }, gone));
}
function drainPanel(i, box) {
  $('sidetitle').textContent = 'Drain';
  const d = [...app.drains()].slice(i * 4, i * 4 + 4);
  box.append(make('p', { className: 'say', textContent: 'Whatever comes this close goes. The deeper it is, the faster it runs.' }),
    slider('Radius', { min: .04, max: .4, value: d[3], show: cm, go: x => { const all = [...app.drains()]; all[i * 4 + 3] = x; app.set_drains(new Float32Array(all)); } }));
  const gone = make('button', { type: 'button', className: 'danger', textContent: 'Delete' });
  gone.onclick = removeSel;
  box.append(make('div', { className: 'acts' }, gone));
}
function probePanel(i, box) {
  $('sidetitle').textContent = `Probe ${'ABCD'[i]}`;
  const list = make('dl', { className: 'read' });
  const cells = ['Temperature', 'Pressure', 'Speed', 'Surface above floor'].map(n => { const d = make('dd'); list.append(make('dt', { textContent: n }), d); return d; });
  watch.push(() => { const p = S.T && probeAt(i); if (p) [degrees1(p[0]), p[1].toFixed(2) + ' kPa', p[2].toFixed(2) + ' m/s', metres(p[3])].forEach((t, n) => { cells[n].textContent = t; }); });
  const gone = make('button', { type: 'button', className: 'danger', textContent: 'Delete' });
  gone.onclick = removeSel;
  box.append(list, make('div', { className: 'acts' }, gone), ...graphPanel());
}
const degrees1 = x => (Math.abs(x) < 200 ? x.toFixed(1) : Math.round(x).toLocaleString('en')) + ' °C';
const probeAt = i => S.T.slice(19 + i * 4, 23 + i * 4);

// ---- the room ------------------------------------------------------------------
const WORLDS = [[0, 'None'], [1.62, 'Moon'], [3.72, 'Mars'], [9.81, 'Earth'], [24.8, 'Jupiter']];
function roomPanel() {
  const r = S.room;
  const send = () => { app.set_room(r[3], r[4], r[6] > .5); app.heat_speed(r[5]); };
  const size = (name, k, lo, hi) => slider(name, { min: lo, max: hi, step: .1, value: r[k], show: metres, mark: false, end: x => resizeRoom(k, x) });
  return [
    size('Width', 0, 1.2, 5), size('Height', 1, 1.2, 3), size('Depth', 2, .8, 3),
    slider('Gravity', { min: 0, max: 25, step: .01, value: r[3], show: x => { const w = WORLDS.find(([g]) => Math.abs(g - x) < .25); return x.toFixed(1) + ' m/s²' + (w ? ', ' + w[1] : ''); }, go: x => { r[3] = x; send(); } }),
    slider('Air', { min: -40, max: 60, step: 1, value: r[4], show: degrees, go: x => { r[4] = x; send(); } }),
    slider('Heat runs faster than motion', { min: 1, max: 250, value: r[5], log: true, show: x => Math.round(x) + '×', go: x => { r[5] = Math.round(x); send(); } }),
    check('Heat and steam get out', r[6] > .5, on => { remember(); r[6] = +on; send(); }),
    check('Night', S.lamp < .5, on => { S.lamp = on ? .1 : 1; app.lamp(S.lamp); }),
  ];
}

// ---- readings --------------------------------------------------------------------
const HEATS = [['Warming the pool', '#3987e5'], ['Warming and melting ice', '#199e70'], ['Carried off by steam and air', '#c98500']];
function readPanel() {
  const list = make('dl', { className: 'read' });
  const heat = make('div', { id: 'heat', hidden: true }), bar = make('div', { className: 'bar' }), keys = make('ul', { className: 'keys' });
  const parts = HEATS.map(([name, c]) => {
    const i = make('i'), b = make('b'), v = make('span');
    i.style.background = b.style.background = c; b.style.height = '10px';
    bar.append(i); keys.append(make('li', {}, b, name, v));
    return [i, v];
  });
  heat.append(make('h3', { textContent: 'Where the ball’s heat has gone' }), bar, keys);
  watch.push(() => {
    const t = S.T;
    if (!t) return;
    const kilo = 1000 * SIZES[S.size] ** 3;
    const rows = [];
    if (t[16] > -200) rows.push(['Hottest steel', degrees(t[16])]);
    if (t[0] > 1) rows.push(['Water', degrees1(t[9])]);
    KINDS.forEach(k => { const m = t[k.id] * kilo; if (m > .05) rows.push([k.name, m >= 1000 ? (m / 1000).toFixed(2) + ' t' : m >= 10 ? Math.round(m) + ' kg' : m.toFixed(1) + ' kg', k.color]); });
    if (t[8] * kilo > .02) rows.push(['Steam', (t[8] * kilo).toFixed(1) + ' kg', '#e8f1f2']);
    if (list.childElementCount !== rows.length * 2) list.replaceChildren(...rows.flatMap(() => [make('dt'), make('dd')]));
    rows.forEach(([n, x, c], i) => {
      const dt = list.children[i * 2], dd = list.children[i * 2 + 1];
      if (dt.dataset.n !== n) { dt.dataset.n = n; dt.textContent = ''; if (c) { const d = make('i'); d.style.background = c; dt.append(d); } dt.append(n); }
      dd.textContent = x;
    });
    // Whatever the pool gave the ice did not come from the ball.
    S.base ??= t;
    const given = S.base[15] - t[15], pool = t[10] - S.base[10], iced = t[11] - S.base[11] + t[12] - S.base[12];
    const show = SCENES[S.scene]?.[0] === 'quench' && !S.kit && given > S.base[15] * .002 && given > 500;
    heat.hidden = !show;
    if (!show) return;
    const got = [pool, iced + Math.min(pool, 0)].map(x => Math.max(x, 0));
    got.push(Math.max(given - got[0] - got[1], 0));
    const all = got.reduce((a, b) => a + b, 0) || 1;
    got.forEach((x, i) => { parts[i][0].style.width = x / all * 100 + '%'; parts[i][1].textContent = Math.round(x / all * 100) + '%'; });
  });
  return [make('h3', { textContent: 'In the tank' }), list, heat, ...(S.probes.length ? graphPanel() : [])];
}

// ---- graphs of what the probes feel ------------------------------------------------
const LINES = ['#3987e5', '#d95926', '#199e70', '#c98500'];
const FEELS = [['Temp', '°C', 0], ['Pressure', 'kPa', 1], ['Speed', 'm/s', 2], ['Level', 'm', 3]];
let feel = 0;
const past = [];   // [time, then sixteen numbers]
function graphPanel() {
  const chart = make('canvas', { className: 'graph', tabIndex: 0 }), keys = make('ul', { className: 'keys' });
  chart.setAttribute('role', 'img');
  let over = null;
  chart.onpointermove = e => { over = e.offsetX; };
  chart.onpointerleave = () => { over = null; };
  const rows = S.probes.map((_, i) => { const b = make('b'), v = make('span'); b.style.background = LINES[i]; keys.append(make('li', {}, b, `Probe ${'ABCD'[i]}`, v)); return v; });
  watch.push(() => {
    const w = chart.clientWidth, h = chart.clientHeight, d = Math.min(devicePixelRatio || 1, 2);
    if (!w || !past.length) return;
    if (chart.width !== Math.round(w * d)) { chart.width = Math.round(w * d); chart.height = Math.round(h * d); }
    const g = chart.getContext('2d'), end = past.at(-1)[0], span = 30;
    const seen = past.filter(p => p[0] > end - span);
    const at = (p, i) => p[1 + i * 4 + FEELS[feel][2]];
    let lo = Infinity, hi = -Infinity;
    for (const p of seen) S.probes.forEach((_, i) => { const y = at(p, i); lo = Math.min(lo, y); hi = Math.max(hi, y); });
    if (feel) lo = Math.min(lo, 0);
    const least = [2, .5, .2, .1][feel];
    if (hi - lo < least) { const m = (hi + lo) / 2; lo = feel ? lo : m - least / 2; hi = lo + least; }
    const pad = (hi - lo) * .08, X = t => (t - end + span) / span * (w - 40) + 36, Y = y => h - 18 - (y - lo + pad) / (hi - lo + 2 * pad) * (h - 26);
    g.setTransform(d, 0, 0, d, 0, 0); g.clearRect(0, 0, w, h);
    g.font = '500 11px Barlow, sans-serif'; g.fillStyle = '#9db4bf'; g.strokeStyle = '#28475a'; g.lineWidth = 1;
    for (const y of [lo, (lo + hi) / 2, hi]) { g.beginPath(); g.moveTo(36, Y(y) + .5); g.lineTo(w - 4, Y(y) + .5); g.stroke(); g.textAlign = 'right'; g.fillText(Math.abs(y) < 10 ? y.toFixed(1) : Math.round(y).toLocaleString('en'), 31, Y(y) + 4); }
    g.textAlign = 'left'; g.fillText('30 s ago', 36, h - 3); g.textAlign = 'right'; g.fillText('now', w - 4, h - 3);
    let mark = seen.at(-1);
    if (over != null) { const t = (over - 36) / (w - 40) * span + end - span; mark = seen.reduce((a, b) => Math.abs(b[0] - t) < Math.abs(a[0] - t) ? b : a); }
    g.lineWidth = 2; g.lineJoin = 'round';
    S.probes.forEach((_, i) => {
      g.strokeStyle = LINES[i]; g.beginPath();
      seen.forEach((p, n) => g[n ? 'lineTo' : 'moveTo'](X(p[0]), Y(at(p, i)))); g.stroke();
      if (over != null) { g.fillStyle = LINES[i]; g.beginPath(); g.arc(X(mark[0]), Y(at(mark, i)), 4, 0, 7); g.fill(); g.strokeStyle = '#0e1e2b'; g.stroke(); }
      const y = at(mark, i);
      rows[i].textContent = (Math.abs(y) < 100 ? y.toFixed(2) : Math.round(y).toLocaleString('en')) + ' ' + FEELS[feel][1] + (over != null ? `, ${(end - mark[0]).toFixed(1)} s ago` : '');
    });
    if (over != null) { g.strokeStyle = '#9db4bf'; g.lineWidth = 1; g.beginPath(); g.moveTo(X(mark[0]), 8); g.lineTo(X(mark[0]), h - 18); g.stroke(); }
    chart.setAttribute('aria-label', `${FEELS[feel][0]} at ${S.probes.length} probes over the last 30 seconds. ` + rows.map((r, i) => `Probe ${'ABCD'[i]}: ${r.textContent}`).join('. '));
  });
  return [make('h3', { textContent: 'Probes' }), choice(FEELS.map(([n], i) => [i, n]), feel, k => { feel = k; }, 'tiles'), chart, keys];
}
