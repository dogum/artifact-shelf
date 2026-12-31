// ---- sound, made on the spot from what the engine reports ------------------------
//
// Nothing is recorded. Noise through filters makes water, hiss and wind; short
// bursts make cracks and knocks. How loud each one is comes from the physics:
// how fast the water moves, how much of it boils, which bonds broke, what burns.

let A = null;
function soundOn() {
  const Ctx = window.AudioContext || window.webkitAudioContext;
  if (!Ctx) return false;
  const c = new Ctx(), out = c.createGain(), limit = c.createDynamicsCompressor(), tape = c.createMediaStreamDestination();
  out.gain.value = .8;
  out.connect(limit); limit.connect(c.destination); limit.connect(tape);
  const noise = c.createBuffer(1, c.sampleRate * 3, c.sampleRate), d = noise.getChannelData(0);
  let low = 0;
  for (let i = 0; i < d.length; i++) { const w = Math.random() * 2 - 1; low = low * .96 + w * .04; d[i] = w * .55 + low * 1.6; }
  const bed = (type, f, q, rate = 1) => {
    const s = c.createBufferSource(), b = c.createBiquadFilter(), g = c.createGain();
    s.buffer = noise; s.loop = true; s.playbackRate.value = rate; s.loopStart = Math.random();
    b.type = type; b.frequency.value = f; b.Q.value = q; g.gain.value = 0;
    s.connect(b).connect(g).connect(out); s.start(0, Math.random() * 2);
    return { b, g };
  };
  A = {
    c, out, tape, noise, snaps: null, steam: 0, speeds: [], quiet: 0,
    wash: bed('bandpass', 420, .5), spray: bed('highpass', 2600, .4), hiss: bed('bandpass', 5200, .6), boil: bed('bandpass', 260, 1.6, .7),
    roar: bed('lowpass', 190, .7, .6), rumble: bed('lowpass', 75, 1, .4), wind: bed('bandpass', 330, .8, .8), drip: 0,
  };
  return true;
}
const soundTrack = () => A?.tape.stream.getAudioTracks()[0];
function burst(f, q, gain, long, type = 'bandpass') {
  const { c, noise, out } = A, t = c.currentTime, s = c.createBufferSource(), b = c.createBiquadFilter(), g = c.createGain();
  s.buffer = noise; b.type = type; b.frequency.value = f; b.Q.value = q;
  g.gain.setValueAtTime(gain, t); g.gain.exponentialRampToValueAtTime(1e-4, t + long);
  s.connect(b).connect(g).connect(out); s.start(t, Math.random() * 2, long + .05);
}
function knock(f, gain, long) {
  const { c, out } = A, t = c.currentTime, o = c.createOscillator(), g = c.createGain();
  o.frequency.setValueAtTime(f * 1.5, t); o.frequency.exponentialRampToValueAtTime(f, t + .03);
  g.gain.setValueAtTime(gain, t); g.gain.exponentialRampToValueAtTime(1e-4, t + long);
  o.connect(g).connect(out); o.start(t); o.stop(t + long + .05);
}
function listen(T, bodies) {
  if (!A || A.c.state !== 'running') return;
  const t = A.c.currentTime, live = S.play || needsTime();
  const set = (bed, v, f) => { bed.g.gain.setTargetAtTime(live ? clamp(v, 0, .9) : 0, t, .09); if (f) bed.b.frequency.setTargetAtTime(f, t, .15); };
  const kilo = 1000 * SIZES[S.size] ** 3, wet = clamp((T[0] + T[4]) * kilo / 1500, 0, 1), fast = T[18];
  // The engine's speed is one that nearly everything stays under, in steps.
  const rush = clamp((fast - 1) / 3.2, 0, 1) * wet;
  const taps = app.taps();
  let run = 0;
  for (let i = 0; i < taps.length; i += 10) run += taps[i + 8] ** 2 * taps[i + 9] * 12;
  if (hold?.pour) run += S.pour.width ** 2 * 20;
  set(A.wash, rush * .42 + clamp(run, 0, .25), 320 + rush * 380);
  set(A.spray, rush * rush * .16 + clamp(run * .25, 0, .07));
  const made = Math.max(T[8] - A.steam, 0) * kilo; A.steam = T[8];
  A.boiling = (A.boiling ?? 0) * .9 + clamp(made * 9 + T[8] * kilo * .02, 0, 1) * .1;
  set(A.hiss, A.boiling * .30, 4200 + A.boiling * 2400); set(A.boil, A.boiling * .5, 210 + A.boiling * 160);
  let burn = 0, wind = 0;
  for (let i = 0; i < bodies.length; i += ROW) {
    if (!bodies[i]) continue;
    if (bodies[i + F.look] === 2) burn += bodies[i + F.burn];
    wind = Math.max(wind, Math.abs(bodies[i + F.wind]));
    // A knock when something heavy stops short.
    const v = Math.hypot(bodies[i + F.vel], bodies[i + F.vel + 1], bodies[i + F.vel + 2]), n = i / ROW, was = A.speeds[n] ?? v, hit = was - v;
    if (live && hit > .9 && t - (A.quiet || 0) > .05) {
      A.quiet = t;
      const e = ownBox(bodies.subarray(i, i + 4)), big = Math.cbrt(e[0] * e[1] * e[2]), look = bodies[i + F.look], loud = clamp(hit * .16, .05, .5);
      if (look === 1) { knock(150 / (big + .12) + 240, loud * .5, .5); knock(410 / (big + .12) + 610, loud * .16, .8); }
      else if (look === 3) burst(260, 1, loud, .16, 'lowpass');
      else knock(34 / (big + .05) + 60, loud * .8, .13);
      burst(700, .7, loud * .35, .06);
    }
    A.speeds[n] = v;
  }
  set(A.roar, clamp(burn * .16, 0, .5)); set(A.wind, clamp(wind * .035, 0, .28), 240 + wind * 26);
  if (live && burn > .05 && Math.random() < clamp(burn * .22, 0, .5)) burst(1400 + Math.random() * 3200, 2.5, .05 + Math.random() * .16, .012 + Math.random() * .03);
  set(A.rumble, clamp(T[6] * kilo / 900, 0, .5));
  const broke = A.snaps == null ? 0 : T[17] - A.snaps; A.snaps = T[17];
  for (let i = 0; i < Math.min(broke, 5); i++) burst(1500 + Math.random() * 2600, 5, .12 + Math.random() * .2, .03 + Math.random() * .06);
}
$('tosound').onclick = () => {
  if (!A && !soundOn()) { say('This browser has no sound to offer.'); return; }
  S.sound = !S.sound;
  if (S.sound) A.c.resume(); else A.c.suspend();
  $('tosound').setAttribute('aria-pressed', S.sound);
  $('tosound').dataset.icon = S.sound ? 'sound' : 'mute';
  dress($('top'));
};
