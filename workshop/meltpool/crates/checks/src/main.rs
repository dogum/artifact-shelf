//! Runs the engine against answers you can work out with a pencil.
//!
//!     cargo run --release -p meltpool-checks            all of them
//!     cargo run --release -p meltpool-checks -- ice     only those matching

use meltpool::*;
use meltpool_checks::rig::Rig;

struct Outcome {
    expected: String,
    got: String,
    pass: bool,
}

fn within(expected: f64, got: f64, slack: f64, unit: &str) -> Outcome {
    Outcome {
        expected: format!("{expected:.3} {unit} (within {slack:.3})"),
        got: format!("{got:.3} {unit}"),
        pass: (expected - got).abs() <= slack,
    }
}

type Check = (&'static str, &'static str, fn() -> Outcome);

const CHECKS: &[Check] = &[
    ("crate-half", "A crate half as dense as water floats half under", crate_half),
    ("beam-corner", "A square beam that dense rolls until a corner points up", beam_corner),
    ("crate-light", "A crate a twentieth as dense stays stable and on top", crate_light),
    ("ice-floats", "Ice floats with 92% of it under water", ice_floats),
    ("still-pool", "A still pool stays still and keeps its volume for 12 s", still_pool),
    ("left-alone", "A stirred pool settles and stays settled, cold or boiling hot", left_alone),
    ("splash", "After a hard splash the water goes back to its true level", splash),
    ("momentum", "A collision in free fall keeps its momentum", momentum),
    ("heat-kept", "No heat appears or vanishes in a sealed tank", heat_kept),
    ("ice-melts", "Ice in warm water ends at the textbook temperature", ice_melts),
    ("heat-off", "With heat flow off, nothing melts", heat_off),
    ("waterline", "Melting ice moves the waterline less than a quarter cell", waterline),
    ("sand-slope", "Sand keeps a slope where water lies flat", sand_slope),
    ("thick", "A thick liquid slows down on a floor as fast as the textbook says", thick),
    ("oil-rises", "Oil under water ends up on top of it", oil_rises),
    ("tap", "A tap fills a tank as fast as its size and speed say", tap),
    ("drain", "A drain empties a tank the way Torricelli says", drain),
    ("undo", "Undo puts every particle back exactly", undo),
    ("save", "A saved world opens at another size with as much of everything", save),
    ("fire", "Flames give off the energy of the wood that is gone", fire),
    (
        "fire-kept",
        "A crate saved while it burns is as burnt, and still burning, when opened",
        fire_kept,
    ),
    ("made-of", "A steel ball made into wood is whole new wood, and back again", made_of),
    ("solid-pour", "Ice and rock can be poured on every grid, from the coarsest up", solid_pour),
    ("pendulum", "A plank on a hinge swings like the textbook says", pendulum),
    ("motor", "A motor turns two bodies against each other, and no more", motor),
    ("lava-sets", "Lava in water turns to rock at the textbook temperature", lava_sets),
    ("tool-grab", "The cursor can drag a crate under, and it pops back up", tool_grab),
    ("tool-freeze", "Freezing makes ice from pool water, and heating melts it", tool_freeze),
    ("cold-steel", "Steel chilled while it lies in water freezes ice on to itself", cold_steel),
    ("ice-lifts", "Ice lifts the steel ball frozen into it once there is enough of it", ice_lifts),
    ("big-ice", "One long piece of ice floats up gently, however big", big_ice),
    ("no-runaway", "Every scene runs for 8 s with nothing going wild", no_runaway),
    ("rough-rounding", "Fine grids stay calm on graphics cards that round down", rough_rounding),
    ("drop-in", "Ice, sand, jelly and a hot ball can join a running scene", drop_in),
];

fn main() {
    let only = std::env::args().nth(1).unwrap_or_default();
    let mut failed = 0;
    for (name, claim, run) in CHECKS.iter().filter(|c| c.0.contains(&only)) {
        let t = std::time::Instant::now();
        let o = run();
        failed += !o.pass as u32;
        println!(
            "{}  {claim}\n      expected {}\n      got      {}   [{name}, {:.0} s]",
            if o.pass { "PASS" } else { "FAIL" },
            o.expected,
            o.got,
            t.elapsed().as_secs_f32()
        );
    }
    std::process::exit(failed.min(1) as i32);
}

fn pool(cells: [u32; 3], dx: f32, depth: f32, temp: f32) -> Scene {
    let mut s = Scene::new(cells, dx);
    let [w, _, d] = s.size();
    s.blocks.push(Block { kind: Kind::Water, min: [0.0; 3], max: [w, depth, d], temp });
    s
}

fn run(rig: &mut Rig, seconds: f32) {
    for _ in 0..(seconds * 60.0).round() as u32 {
        rig.frame();
    }
}

/// Mean height of the first body over the next `seconds`.
fn mean_height(rig: &mut Rig, seconds: f32) -> f64 {
    let n = (seconds * 60.0) as u32 / 5;
    let mut sum = 0.0;
    for _ in 0..n {
        run(rig, 5.0 / 60.0);
        sum += rig.bodies()[0].pos[1] as f64;
    }
    sum / n as f64
}

fn crate_half() -> Outcome {
    let dx = 0.05;
    let mut s = pool([20, 22, 20], dx, 0.5, 20.0);
    s.solids.push(Solid::crate_box([0.2, 0.15, 0.2], [0.5, 0.7, 0.5], 0.5));
    let mut rig = Rig::new(&s);
    run(&mut rig, 3.0);
    // Half of it displaces 0.024 m3, raising 1 m2 of water by 0.024 m, and its
    // middle sits exactly at the waterline.
    within(0.524, mean_height(&mut rig, 1.5), 0.2 * dx as f64, "m")
}

fn beam_corner() -> Outcome {
    let mut s = pool([22, 18, 18], 0.05, 0.5, 20.0);
    let mut b = Solid::crate_box([0.15, 0.15, 0.32], [0.55, 0.56, 0.45], 0.5);
    b.turn = [0.0, 0.0, 0.14];
    s.solids.push(b);
    let mut rig = Rig::new(&s);
    run(&mut rig, 6.0);
    let q = rig.bodies()[0].rot;
    let tilt = (2.0 * q[2].atan2(q[3])).to_degrees().rem_euclid(90.0);
    within(45.0, tilt as f64, 8.0, "degrees")
}

fn crate_light() -> Outcome {
    let mut s = pool([20, 22, 20], 0.05, 0.5, 20.0);
    s.solids.push(Solid::crate_box([0.2, 0.15, 0.2], [0.5, 0.7, 0.5], 0.05));
    let mut rig = Rig::new(&s);
    run(&mut rig, 2.0);
    let y = mean_height(&mut rig, 1.0);
    let v = rig.bodies()[0].vel.iter().map(|v| v * v).sum::<f32>().sqrt();
    Outcome {
        expected: "middle 0.60 to 0.70 m up, slower than 0.3 m/s".into(),
        got: format!("{y:.3} m up, {v:.3} m/s"),
        pass: (0.60..0.70).contains(&y) && v < 0.3,
    }
}

fn ice_floats() -> Outcome {
    let h = 0.08;
    let mut s = Scene::new([18, 20, 18], h);
    s.blocks.push(Block {
        kind: Kind::Ice,
        min: [0.40, 0.64, 0.40],
        max: [1.04, 1.04, 1.04],
        temp: -5.0,
    });
    s.blocks.push(Block { kind: Kind::Water, min: [0.0; 3], max: [1.44, 0.96, 1.44], temp: 0.5 });
    let mut rig = Rig::new(&s);
    rig.sim.params.glue = 1e9; // keep it whole; this one is about floating
    rig.sim.set_heat_speed(0.0);
    let water = rig.read().0.iter().filter(|q| q.is(Kind::Water)).count() as f64;
    // Water and the drowned part of the ice fill the tank up to here.
    let slab = 0.64 * 0.4 * 0.64;
    let level = (water / 8.0 * (h as f64).powi(3) + slab * 0.917) / (1.44 * 1.44);
    // It bobs about once every 1.5 s; let that die down, then average it out.
    run(&mut rig, 4.5);
    let mut under = 0.0;
    for _ in 0..15 {
        run(&mut rig, 0.1);
        let (p, _) = rig.read();
        let y: Vec<_> = p.iter().filter(|q| q.is(Kind::Ice)).map(|q| q.x[1] as f64).collect();
        let bottom = y.iter().sum::<f64>() / y.len() as f64 - 0.2;
        under += (level - bottom) / 0.4 * 100.0 / 15.0;
    }
    within(91.7, under, 2.0, "%")
}

fn still_pool() -> Outcome {
    let mut rig = Rig::new(&pool([20, 14, 20], 0.1, 1.0, 20.0));
    let height = |p: &[Particle]| {
        let m: f64 = p.iter().map(|q| q.mass() as f64).sum();
        p.iter().map(|q| q.mass() as f64 * q.x[1] as f64).sum::<f64>() / m
    };
    let before = height(&rig.read().0);
    run(&mut rig, 12.0);
    let (p, _) = rig.read();
    let change = (height(&p) - before) / before * 100.0;
    let n = p.len() as f64;
    let rms = (p.iter().map(|q| q.v.iter().map(|v| (*v as f64).powi(2)).sum::<f64>()).sum::<f64>()
        / n)
        .sqrt();
    Outcome {
        expected: "height changes under 0.5%, water slower than 0.005 m/s".into(),
        got: format!("{change:+.2}% height, {rms:.3} m/s"),
        pass: change.abs() < 0.5 && rms < 0.005,
    }
}

/// A slab slides along the floor of a channel in zero gravity. The floor and
/// the two sides hold it back; the top is free. The answer is a product of two
/// sums of sines.
fn thick() -> Outcome {
    let (h, nu, speed) = (0.05_f32, 0.012_f32, 0.3_f32);
    let mut s = Scene::new([60, 14, 14], h);
    s.gravity = 0.0;
    let [length, _, w] = s.size();
    let deep = 0.4;
    let (min, max) = ([0.4, 0.0, 0.0], [length - 0.6, deep, w]);
    s.blocks.push(Block { kind: Kind::Honey, min, max, temp: 20.0 });
    let rig = Rig::new(&s);
    let mut p = rig.read().0;
    p.iter_mut().for_each(|q| q.v[0] = speed);
    rig.queue.write_buffer(rig.sim.particle_buffer(), 0, bytemuck::cast_slice(&p));
    let ends = |from: f32, to: f32, rig: &Rig| {
        let p = rig.read().0;
        let mid: Vec<_> = p.iter().filter(|q| q.x[0] > from && q.x[0] < to).collect();
        mid.iter().map(|q| q.v[0] as f64).sum::<f64>() / mid.len() as f64
    };
    // The same slab with nothing thick about it shows what the grid costs.
    let mut runs = [0.0; 2];
    for (i, v) in [nu, 0.0].into_iter().enumerate() {
        let mut r = Rig::new(&s);
        r.queue.write_buffer(r.sim.particle_buffer(), 0, bytemuck::cast_slice(&p));
        r.sim.params.materials[Kind::Honey as usize].thick = v;
        r.sim.params.materials[Kind::Honey as usize].thin = 0.0;
        r.sim.params.syrup = (i == 0) as u32;
        run(&mut r, 1.0);
        runs[i] = ends(1.1, 2.0, &r);
    }
    let sum = |size: f64, free: bool| {
        (0..40)
            .map(|n| {
                let k = (2 * n + 1) as f64 * std::f64::consts::PI
                    / if free { 2.0 * size } else { size };
                let c = 8.0 / (((2 * n + 1) as f64 * std::f64::consts::PI).powi(2));
                c * (-(nu as f64) * k * k).exp()
            })
            .sum::<f64>()
    };
    let want = speed as f64 * sum(deep as f64, true) * sum(w as f64, false);
    let mut o = within(want, runs[0], 0.06 * speed as f64, "m/s after 1 s");
    o.got += &format!(", from {speed} m/s; with no thickness {:.3}", runs[1]);
    o
}

/// A tap fills a tank as fast as its size and speed say.
fn tap() -> Outcome {
    let mut s = Scene::new([20, 20, 16], 0.06);
    s.capacity = 60_000;
    let t = Tap {
        kind: Kind::Water,
        temp: 40.0,
        pos: [0.6, 1.1, 0.48],
        dir: [0.0, -1.0, 0.0],
        radius: 0.08,
        speed: 1.0,
    };
    s.taps.push(t);
    let mut rig = Rig::new(&s).thrifty();
    run(&mut rig, 5.0);
    let p = rig.read().0;
    let litres = p.iter().map(|q| q.mass()).sum::<f32>() * 0.06_f32.powi(3) * 1000.0;
    let want = std::f32::consts::PI * 0.08 * 0.08 * 1000.0 * 5.0;
    let high = p.iter().filter(|q| q.x[1] < 0.5).map(|q| q.x[1]).fold(0.0, f32::max);
    let mut o = within(want as f64, litres as f64, want as f64 * 0.02, "litres in 5 s");
    o.got += &format!(", up to {high:.2} m");
    o.pass &= high > 0.05;
    o
}

/// A drain in the floor runs as Torricelli says: the root of the depth falls
/// at a steady rate. In the end nothing is left, and the list is cut short.
fn drain() -> Outcome {
    let h = 0.05;
    let mut s = Scene::new([20, 20, 20], h);
    s.blocks.push(Block { kind: Kind::Water, min: [0.0; 3], max: [1.0, 0.7, 1.0], temp: 20.0 });
    s.drains.push(Drain { pos: [0.5, 0.0, 0.5], radius: 0.075 });
    let mut rig = Rig::new(&s).thrifty();
    let depth = |rig: &Rig| {
        let p = rig.read().0;
        p.iter().filter(|q| q.kind() < 8).map(|q| q.mass()).sum::<f32>() * h.powi(3)
    };
    run(&mut rig, 0.5);
    let mut d = vec![depth(&rig)];
    while d.len() < 40 && *d.last().unwrap() > 0.12 {
        run(&mut rig, 0.25);
        d.push(depth(&rig));
    }
    let n = d.len() - 1;
    let line = |i: usize| d[0].sqrt() + (d[n].sqrt() - d[0].sqrt()) * i as f32 / n as f32;
    let off = (0..=n).map(|i| (d[i].sqrt() / line(i) - 1.0).abs()).fold(0.0, f32::max) * 100.0;
    run(&mut rig, 12.0);
    let (left, count) = (depth(&rig) * 1000.0, rig.sim.count());
    let rate = (d[0].sqrt() - d[n].sqrt()) / (n as f32 * 0.25);
    // Area the hole would need to have, at 0.6 of the full speed.
    let hole = rate * 2.0 / (2.0 * 9.81_f32).sqrt() / 0.6;
    Outcome {
        expected: "root of the depth on a straight line (within 8%), then a film of under 1.5% and 1500 particles left".into(),
        got: format!("{off:.1}% off, as a hole of {:.0} cm^2; {left:.1} litres, {count} particles", hole * 1e4),
        pass: off < 8.0 && left < 10.5 && count < 1500,
    }
}

/// Going back puts every particle and body exactly where it was.
fn undo() -> Outcome {
    let mut s = scenes::floaters(0.1);
    s.capacity = 80_000;
    let mut rig = Rig::new(&s).thrifty();
    run(&mut rig, 0.7);
    let submit = |rig: &mut Rig, f: &mut dyn FnMut(&mut Rig, &mut wgpu::CommandEncoder)| {
        let mut e = rig.device.create_command_encoder(&Default::default());
        f(rig, &mut e);
        rig.queue.submit([e.finish()]);
    };
    let mut kept = None;
    submit(&mut rig, &mut |rig, e| kept = Some(rig.sim.snapshot(&rig.shop, e)));
    let kept = kept.unwrap();
    let before = rig.read();
    let queue = rig.queue.clone();
    rig.sim.remove_solid(&queue, 1);
    rig.sim.add_block(
        &queue,
        &Block { kind: Kind::Ice, min: [1.0, 1.5, 0.5], max: [1.4, 1.8, 0.9], temp: -10.0 },
    );
    run(&mut rig, 1.0);
    let moved = rig.read().0.len() != before.0.len();
    submit(&mut rig, &mut |rig, e| rig.sim.restore(e, &kept));
    let after = rig.read();
    let same = bytemuck::cast_slice::<_, u8>(&before.0) == bytemuck::cast_slice::<_, u8>(&after.0)
        && bytemuck::cast_slice::<_, u8>(&before.1) == bytemuck::cast_slice::<_, u8>(&after.1);
    run(&mut rig, 3.0);
    let v = rig.read().0.iter().flat_map(|q| q.v).map(|v| v.abs()).fold(0.0, f32::max);
    Outcome {
        expected: "every byte the same, and it runs on calmly".into(),
        got: format!(
            "{}, up to {v:.1} m/s later, {:.1} MB kept",
            if same { "the same" } else { "different" },
            kept.bytes as f32 / 1e6
        ),
        pass: moved && same && v < 6.0,
    }
}

/// A world saved as a map opens at another size with as much of everything.
fn save() -> Outcome {
    let (h1, h2) = (0.06, 0.1);
    let mut s = Scene::new([40, 30, 30], h1);
    let [w, _, d] = s.size();
    let put = |kind, min, max, temp| Block { kind, min, max, temp };
    s.blocks.push(put(Kind::Ice, [0.6, 0.42, 0.6], [1.2, 0.78, 1.2], -15.0));
    s.blocks.push(put(Kind::Water, [0.0; 3], [w * 0.7, 0.72, d], 60.0));
    s.blocks.push(put(Kind::Honey, [w * 0.7, 0.0, 0.0], [w, 0.54, d], 20.0));
    // Hot oil takes up a fifth more room than cold.
    s.blocks.push(put(Kind::Oil, [w * 0.7, 0.54, 0.0], [w, 0.96, d], 280.0));
    s.solids.push(Solid::crate_box([0.15; 3], [2.0, 1.3, 0.9], 0.4));
    let rig = Rig::new(&s);
    let p = rig.read().0;
    let map = Voxels::of(&p, s.size(), h1, 0.12);
    let again = Rig::new(&Scene { h: h2, cells: [24, 18, 18], ..s.with(map.clone()) });
    let q = again.read().0;
    let sum = |p: &[Particle], k: Kind, h: f32| {
        let mine = || p.iter().filter(|q| q.is(k));
        let m = mine().map(|q| q.mass()).sum::<f32>();
        (m * h.powi(3) * 1000.0, mine().map(|q| q.mass() * temp_of(q.kind(), q.h)).sum::<f32>() / m)
    };
    let (mut worst, mut warm, mut told) = (0.0_f32, 0.0_f32, String::new());
    for k in [Kind::Ice, Kind::Water, Kind::Honey, Kind::Oil] {
        let (a, b) = (sum(&p, k, h1), sum(&q, k, h2));
        worst = worst.max((b.0 / a.0 - 1.0).abs() * 100.0);
        warm = warm.max((b.1 - a.1).abs());
        told += &format!("{k:?} {:.0} to {:.0} kg, ", a.0, b.0);
    }
    Outcome {
        expected: "as much of each (within 8%), as warm (within 3 C)".into(),
        got: format!("{told}{worst:.1}% and {warm:.1} C off, {} cubes", map.what.len()),
        pass: worst < 8.0 && warm < 3.0,
    }
}

/// A burning crate goes into a file and comes out again, as the page does it.
fn fire_kept() -> Outcome {
    let h = 0.08;
    let mut s = Scene::new([25, 30, 25], h);
    (s.heat_speed, s.air_loss) = (60.0, 15.0);
    let mut c = Solid::crate_box([0.12; 3], [1.0, 0.3, 1.0], 0.5);
    c.hold = Hold::Fixed;
    s.solids.push(c);
    let mut rig = Rig::new(&s);
    rig.sim.relight(&rig.queue, 0, 0.8, 0.3);
    run(&mut rig, 0.6);
    let old = rig.bodies()[0];
    let mut again = Rig::new(&Scene { solids: vec![Solid::from_body(&old, &[])], ..s });
    again.sim.relight(&again.queue, 0, old.fuel, old.burn);
    run(&mut again, 0.1);
    let new = again.bodies()[0];
    run(&mut again, 2.0);
    let later = again.bodies()[0];
    Outcome {
        expected:
            "as much wood left (within 2%), as much of it alight (within 0.1), and burning on"
                .into(),
        got: format!(
            "{:.1}% left, then {:.1}%; {:.2} alight, then {:.2}; 2 s later {:.1}% and {:.2}",
            old.fuel * 100.0,
            new.fuel * 100.0,
            old.burn,
            new.burn,
            later.fuel * 100.0,
            later.burn
        ),
        pass: old.fuel < 0.8
            && (new.fuel - old.fuel).abs() < 0.02
            && (new.mass / old.mass - 1.0).abs() < 0.02
            && (new.burn - old.burn).abs() < 0.1
            && later.fuel < new.fuel - 0.01
            && later.burn > 0.5 * old.burn,
    }
}

/// Changes what a ball is made of twice, as the inspector does it.
fn made_of() -> Outcome {
    let h = 0.08;
    let mut s = Scene::new([12, 14, 12], h);
    s.heat_speed = 60.0;
    s.solids.push(Solid::steel_ball(0.15, [0.48, 0.16, 0.48], 20.0));
    let mut rig = Rig::new(&s);
    run(&mut rig, 0.5);
    let litres = 4.0 / 3.0 * std::f32::consts::PI * 0.15_f32.powi(3) * 1000.0;
    let mut weighs = |rho: f32, look, heat_cap, exchange| {
        let mut b = rig.sim.solid(0).unwrap();
        (b.density, b.look, b.heat_cap, b.exchange) = (rho, look, heat_cap, exchange);
        rig.sim.change_solid(&rig.queue, 0, &b);
        run(&mut rig, 1.0);
        let b = rig.bodies()[0];
        (b.mass * 1000.0 * h.powi(3), b.fuel)
    };
    let (wood, left) = weighs(0.55, 2, 0.4, 0.0);
    let (steel, none) = weighs(7.85, 1, 0.117, 1.0);
    Outcome {
        expected: format!(
            "{:.2} kg with all its wood left, then {:.1} kg and nothing to burn (within 1%)",
            0.55 * litres,
            7.85 * litres
        ),
        got: format!("{wood:.2} kg with {:.0}% left, then {steel:.1} kg", left * 100.0),
        pass: (wood / litres / 0.55 - 1.0).abs() < 0.01
            && left > 0.99
            && (steel / litres / 7.85 - 1.0).abs() < 0.01
            && none < 0.0,
    }
}

/// Every cell size the page offers, down to where it gets slow to check.
fn solid_pour() -> Outcome {
    let (mut least, mut told) = (f32::MAX, String::new());
    for h in [0.12_f32, 0.1, 0.075] {
        for (kind, temp) in [(Kind::Ice, -12.0), (Kind::Rock, 20.0)] {
            let mut s = Scene::new([1.6, 1.8, 1.6].map(|v: f32| (v / h).round() as u32), h);
            s.capacity = 60_000;
            let mut rig = Rig::new(&s);
            rig.sim.pour(Some(Tap {
                kind,
                temp,
                pos: [0.8, 1.4, 0.8],
                dir: [0.0, -1.0, 0.0],
                radius: 0.1,
                speed: 1.6,
            }));
            run(&mut rig, 2.0);
            let p = rig.read().0;
            let made: f32 = p.iter().filter(|q| q.is(kind)).map(|q| q.mass()).sum();
            let rho = if kind == Kind::Ice { 0.917 } else { 2.5 };
            let litres = made / rho * h.powi(3) * 1000.0;
            least = least.min(litres);
            told += &format!("{kind:?} at {:.0} mm {litres:.0}, ", h * 1000.0);
        }
    }
    Outcome {
        expected: "45 litres each in 2 s, in lumps, so over 20".into(),
        got: format!("{}litres", told),
        pass: least > 20.0,
    }
}

/// What burns away of a crate is what its flames give off. Then it is dropped
/// in water, and goes out.
fn fire() -> Outcome {
    let h = 0.08;
    let mut s = Scene::new([25, 36, 25], h);
    (s.heat_speed, s.air_loss) = (60.0, 15.0);
    s.blocks.push(Block { kind: Kind::Water, min: [0.0; 3], max: [2.0, 0.40, 2.0], temp: 20.0 });
    let mut c = Solid::crate_box([0.12; 3], [1.0, 0.76, 1.0], 0.5);
    c.hold = Hold::Fixed;
    s.solids.push(c);
    let mut rig = Rig::new(&s);
    let m0 = rig.bodies()[0].mass;
    let hot: Vec<[f32; 4]> = vec![[450.0, 1.0, 0.0, 0.0]; 512];
    rig.queue.write_buffer(rig.sim.skin_buffer(), 0, bytemuck::cast_slice(&hot));
    let slots = [25, 36, 25].map(|x: u64| x + 2).iter().product::<u64>();
    // Power of the flames, from the vapour that is burning: it goes with a
    // time constant of 0.16 s.
    let mut energy = 0.0_f64;
    for _ in 0..360 {
        rig.frame();
        let g = rig.fetch(rig.sim.debug_buffers().0, slots * 7 * 16);
        let g: Vec<[f32; 4]> = bytemuck::pod_collect_to_vec(&g);
        let v: f64 = g[(slots * 6) as usize..].iter().map(|w| w[3] as f64).sum();
        // What is left after a step says what burnt in it.
        let k = (1.0_f64 / 60.0 / 0.16).exp() - 1.0;
        energy += v * k * 100.0 * 1206.0 * (h as f64).powi(3);
    }
    let b = rig.bodies()[0];
    let lost = 0.75 * (1.0 - b.fuel) * m0 * 1000.0 * h.powi(3);
    // The wood burns on the clock for heat, sixty times faster than the air.
    let want = lost as f64 * 13.0e6 / 60.0;
    let kilos = (m0 - b.mass) * 1000.0 * h.powi(3);
    let queue = rig.queue.clone();
    let all = rig.bodies();
    rig.sim.poke(&queue, 0, |b| *b = Body { hold: 0, vel: [0.0, -2.0, 0.0], ..all[0] });
    run(&mut rig, 2.5);
    let wet = rig.bodies()[0];
    Outcome {
        expected: format!(
            "{:.0} kJ from {lost:.2} kg of wood (within 5%), and mostly out after a swim",
            want / 1e3
        ),
        got: format!(
            "{:.0} kJ, {kilos:.2} kg lighter, burning {:.2} before and {:.2} after a swim",
            energy / 1e3,
            b.burn,
            wet.burn
        ),
        pass: (energy / want - 1.0).abs() < 0.05
            && (kilos / lost - 1.0).abs() < 0.02
            && b.burn > 0.3
            && wet.burn < 0.2,
    }
}

/// A plank on a hinge swings like the textbook says, and keeps swinging.
fn pendulum() -> Outcome {
    let mut s = Scene::new([24, 24, 12], 0.06);
    let (half, d) = ([0.05, 0.35, 0.05], 0.30);
    let tilt = 0.12_f32;
    let at = [0.72, 1.1, 0.36];
    let pos = [at[0] + d * tilt.sin(), at[1] - d * tilt.cos(), at[2]];
    let mut plank = Solid::crate_box(half, pos, 0.6);
    plank.turn = [0.0, 0.0, tilt];
    plank.hold =
        Hold::Hinge(Hinge { at, axis: [0.0, 0.0, 1.0], on: None, speed: 0.0, torque: 0.0 });
    s.solids.push(plank);
    let mut rig = Rig::new(&s);
    let own = (half[0] * half[0] + half[1] * half[1]) / 3.0;
    let want = 2.0
        * std::f32::consts::PI
        * ((own + d * d) / (9.81 * d)).sqrt()
        * (1.0 + tilt * tilt / 16.0);
    let (mut last, mut crossings, mut high) = (d * tilt, Vec::new(), 0.0_f32);
    for f in 1..=900 {
        rig.frame();
        let x = rig.bodies()[0].pos[0] - at[0];
        if last < 0.0 && x >= 0.0 {
            crossings.push((f as f32 - x / (x - last)) / 60.0);
        }
        last = x;
        if f > 780 {
            high = high.max(x.abs());
        }
    }
    let n = crossings.len() - 1;
    let got = (crossings[n] - crossings[0]) / n as f32;
    let kept = high / (d * tilt.sin()) * 100.0;
    Outcome {
        expected: format!("{want:.3} s a swing (within 1%), as wide after 15 s"),
        got: format!("{got:.3} s, {kept:.0}% as wide"),
        pass: (got / want - 1.0).abs() < 0.01 && (kept - 100.0).abs() < 4.0,
    }
}

/// A motor between two bodies in free fall turns both, by as much spin one way
/// as the other, no faster than its strength allows.
fn motor() -> Outcome {
    let mut s = Scene::new([20, 20, 20], 0.06);
    s.gravity = 0.0;
    let c = [0.6, 0.6, 0.6];
    let mut hub = Solid::steel_ball(0.12, c, 20.0);
    hub.density = 2.0;
    s.solids.push(hub);
    let mut disc = Solid {
        shape: Shape::Cylinder { r: 0.2, half: 0.04 },
        ..Solid::crate_box([0.1; 3], [0.6, 0.8, 0.6], 0.5)
    };
    disc.hold = Hold::Hinge(Hinge {
        at: [0.6, 0.8, 0.6],
        axis: [0.0, 1.0, 0.0],
        on: Some(0),
        speed: 6.0,
        torque: 0.05,
    });
    s.solids.push(disc);
    let mut rig = Rig::new(&s);
    let b = rig.bodies();
    let i = [0, 1].map(|k| b[k].inertia[1] * 1000.0 * 0.06_f32.powi(3));
    // Both speed up under 0.05 N m until they turn at 6 rad/s to each other.
    run(&mut rig, 0.5);
    let early = rig.bodies();
    let want = 0.05 * 0.5 * (1.0 / i[0] + 1.0 / i[1]);
    let got = early[1].spin[1] - early[0].spin[1];
    run(&mut rig, 6.0);
    let late = rig.bodies();
    let end = late[1].spin[1] - late[0].spin[1];
    let total = i[1] * late[1].spin[1] + i[0] * late[0].spin[1];
    let left = (total / (i[1] * late[1].spin[1])).abs() * 100.0;
    let apart = (0..3).map(|k| (late[1].pos[k] - late[0].pos[k]).powi(2)).sum::<f32>().sqrt();
    Outcome {
        expected: format!(
            "{want:.2} rad/s after 0.5 s, 6.00 in the end, no spin from nowhere, 0.200 m apart"
        ),
        got: format!("{got:.2}, {end:.2}, {left:.1}% left over, {apart:.3} m"),
        pass: (got / want - 1.0).abs() < 0.04
            && (end - 6.0).abs() < 0.1
            && left < 2.0
            && (apart - 0.2).abs() < 0.004,
    }
}

fn oil_rises() -> Outcome {
    let mut s = Scene::new([24, 24, 16], 0.05);
    let [w, _, d] = s.size();
    s.blocks.push(Block { kind: Kind::Oil, min: [0.0; 3], max: [w, 0.25, d], temp: 20.0 });
    s.blocks.push(Block {
        kind: Kind::Water,
        min: [0.0, 0.25, 0.0],
        max: [w, 0.75, d],
        temp: 20.0,
    });
    let mut rig = Rig::new(&s);
    run(&mut rig, 25.0);
    let (p, _) = rig.read();
    let mean = |k: Kind| {
        let v: Vec<f64> = p.iter().filter(|q| q.is(k)).map(|q| q.x[1] as f64).collect();
        (v.iter().sum::<f64>() / v.len() as f64, v)
    };
    let (oil, all) = mean(Kind::Oil);
    let (water, _) = mean(Kind::Water);
    let up = all.iter().filter(|&&y| y > 0.45).count() as f64 / all.len() as f64 * 100.0;
    Outcome {
        expected: "oil centred at 0.625 m, water at 0.250 m, 95% of the oil in its layer, give or take a cell".into(),
        got: format!("oil {oil:.3} m, water {water:.3} m, {up:.1}% in its layer"),
        pass: (oil - 0.625).abs() < 0.02 && (water - 0.25).abs() < 0.02 && up > 95.0,
    }
}

fn lava_sets() -> Outcome {
    let mut s = Scene::new([20, 20, 16], 0.05);
    s.heat_speed = 60.0;
    let [w, _, d] = s.size();
    let lava =
        Block { kind: Kind::Lava, min: [0.3, 0.62, 0.25], max: [0.6, 0.77, 0.55], temp: 1200.0 };
    s.blocks.push(lava);
    s.blocks.push(Block { kind: Kind::Water, min: [0.0; 3], max: [w, 0.6, d], temp: 15.0 });
    let mut rig = Rig::new(&s);
    let sum = |p: &[Particle], k: Kind| {
        p.iter().filter(|q| q.is(k)).map(|q| q.mass() as f64).sum::<f64>()
    };
    let p0 = rig.read().0;
    let (lava, water) = (sum(&p0, Kind::Lava), sum(&p0, Kind::Water));
    let heat = |p: &[Particle]| p.iter().map(|q| (q.mass() * q.h) as f64).sum::<f64>();
    let before = heat(&p0);
    // Both on one temperature, all the lava's own heat in the water.
    let start = ROCK_LIQUID as f64 + 150.0 * 0.25;
    let want = (lava * start + water * 15.0) / (lava * 0.25 + water);
    run(&mut rig, 30.0);
    let p = rig.read().0;
    let rock: Vec<_> = p.iter().filter(|q| q.is(Kind::Rock)).collect();
    let t = rock.iter().map(|q| (q.h / 0.25) as f64).sum::<f64>() / rock.len().max(1) as f64;
    let y = rock.iter().map(|q| q.x[1] as f64).sum::<f64>() / rock.len().max(1) as f64;
    let pool = p.iter().filter(|q| q.is(Kind::Water)).map(|q| (q.h - FUSION) as f64).sum::<f64>()
        / p.iter().filter(|q| q.is(Kind::Water)).count() as f64;
    let lost = (heat(&p) - before) / (lava * start) * 100.0;
    let set = sum(&p, Kind::Rock) / lava * 100.0;
    Outcome {
        expected: format!("{want:.1} C (within 1.0), all of it rock on the floor, no heat lost"),
        got: format!(
            "rock {t:.1} C, water {pool:.1} C, {set:.0}% set, middle at {y:.2} m, heat {lost:+.2}%"
        ),
        pass: (t - want).abs() < 1.0
            && (pool - want).abs() < 1.0
            && set > 99.0
            && y < 0.2
            && lost.abs() < 0.5,
    }
}

/// Water that has been stirred no longer fills its cells evenly. The solver
/// once took the fuller cells to be heavier, and a pool left to itself churned
/// for ever; hot water, being swollen, churned worst.
fn left_alone() -> Outcome {
    let speed = |temp: f32| {
        let mut s = scenes::floaters(0.1);
        s.blocks[0].temp = temp;
        s.solids.iter_mut().for_each(|b| b.exchange = 0.0);
        let mut rig = Rig::new(&s).thrifty();
        [4.0, 12.0, 8.0].map(|t| {
            run(&mut rig, t);
            let (p, _) = rig.read();
            let sum: f64 = p.iter().flat_map(|q| q.v).map(|v| (v as f64).powi(2)).sum();
            (sum / p.len() as f64).sqrt()
        })
    };
    let [cold, hot] = [20.0, 100.0].map(speed);
    Outcome {
        expected: "under 0.03 m/s after 16 s, and still so 8 s later".into(),
        got: format!(
            "at 20 C {:.3}, {:.3}, {:.3} m/s, at 100 C {:.3}, {:.3}, {:.3}",
            cold[0], cold[1], cold[2], hot[0], hot[1], hot[2]
        ),
        pass: [cold, hot].iter().all(|v| v[1] < 0.03 && v[2] < 0.03),
    }
}

/// A long stroke of the freezer leaves one rigid piece of ice. Its weight and
/// balance are added up in whole numbers, which once ran over: the ice went
/// off like a bomb.
fn big_ice() -> Outcome {
    let mut s = scenes::floaters(0.05);
    s.solids.clear();
    let mut rig = Rig::new(&s).thrifty();
    rig.sim.press(Tool::Freeze, [0.0, 9.0, 0.0], [0.0, 1.0, 0.0], [0.0; 3], true);
    rig.sim.release();
    let tag = (450 << 8) | Kind::Ice as u32;
    let length = s.size()[0];
    for step in 1..=10 {
        rig.frame();
        let mut p = rig.read().0;
        for q in p.iter_mut().filter(|q| q.is(Kind::Water)) {
            let off = [q.x[1] - 0.5, q.x[2] - 1.2].map(|v| v * v).iter().sum::<f32>().sqrt();
            if off < 0.034 * step as f32 && q.x[0] > 0.15 && q.x[0] < length - 0.15 {
                q.h = -5.0;
                q.tag = (q.tag & 0xff00_0000) | tag;
            }
        }
        rig.queue.write_buffer(rig.sim.particle_buffer(), 0, bytemuck::cast_slice(&p));
    }
    let (mut ice, mut any, mut high, mut piece, mut calm) =
        (0.0_f32, 0.0_f32, 0.0_f32, 0.0_f32, 0.0_f32);
    for _ in 0..12 {
        run(&mut rig, 0.25);
        // The biggest piece, however many grains it has by now.
        let all = rig.grains();
        let big = all.iter().max_by(|a, b| a.cmass.total_cmp(&b.cmass)).unwrap();
        piece = piece.max(big.cmass);
        calm = calm.max(big.cvel.iter().map(|v| v * v).sum::<f32>().sqrt());
        for q in &rig.read().0 {
            let v = q.v.iter().map(|v| v * v).sum::<f32>().sqrt();
            any = any.max(v);
            if q.is(Kind::Ice) {
                ice = ice.max(v);
                high = high.max(q.x[1]);
            }
        }
    }
    let made = ice_mass(&rig);
    Outcome {
        expected: "over 7000 cells in one piece, slower than 1 m/s; no splinter past 5 m/s or up to the top"
            .into(),
        got: format!(
            "{piece:.0} of {made:.0} cells in one piece, {calm:.2} m/s; splinters up to {ice:.1} m/s and {high:.2} m; water up to {any:.1} m/s"
        ),
        pass: piece > 7000.0 && calm < 1.0 && ice < 5.0 && any < 12.0 && high < 1.9,
    }
}

fn splash() -> Outcome {
    let h = 0.08;
    let mut s = pool([20, 26, 20], h, 0.8, 20.0);
    for (x, z) in [(0.4, 0.4), (1.2, 0.5), (0.8, 1.2)] {
        s.solids.push(Solid { exchange: 0.0, ..Solid::steel_ball(0.18, [x, 1.8, z], 20.0) });
    }
    let mut rig = Rig::new(&s);
    let water = rig.read().0.len() as f64 / 8.0 * (h as f64).powi(3);
    let balls = 3.0 * 4.0 / 3.0 * std::f64::consts::PI * 0.18_f64.powi(3);
    let level = (water + balls) / 1.6_f64.powi(2);
    run(&mut rig, 5.0);
    // Twice the mean height of the water, corrected for the balls on the
    // floor, is its depth.
    let mut mean = 0.0;
    for _ in 0..15 {
        run(&mut rig, 0.1);
        let (p, _) = rig.read();
        mean += p.iter().map(|q| q.x[1] as f64).sum::<f64>() / p.len() as f64 / 15.0;
    }
    let depth = (2.0 * (mean * water + 0.18 * balls) / 1.6_f64.powi(2)).sqrt();
    within(level * 1000.0, depth * 1000.0, 20.0, "mm deep")
}

/// No gravity, no walls in reach: a ball flies into blocks at rest, one behind
/// the other. Returns the change in total momentum and the share the ball gave
/// away, both in percent.
fn collide(kinds: &[Kind]) -> (f64, f64) {
    let mut s = Scene::new([34, 16, 16], 0.06);
    s.gravity = 0.0;
    for (i, &kind) in kinds.iter().enumerate() {
        let x = 0.72 + 0.36 * i as f32;
        let temp = if kind == Kind::Ice { -5.0 } else { 5.0 };
        let (min, max) = ([x, 0.30, 0.30], [x + 0.24, 0.66, 0.66]);
        s.blocks.push(Block { kind, min, max, temp });
    }
    let mut b = Solid::steel_ball(0.15, [0.45, 0.48, 0.48], 20.0);
    b.density = 2.0;
    b.vel = [2.0, 0.0, 0.0];
    s.solids.push(b);
    let mut rig = Rig::new(&s);
    let sum = |rig: &Rig| {
        let (p, b) = rig.read();
        let mine = b[0].mass as f64 * b[0].vel[0] as f64;
        let theirs: f64 = p.iter().map(|q| q.mass() as f64 * q.v[0] as f64).sum();
        (mine, mine + theirs)
    };
    let before = sum(&rig).1;
    run(&mut rig, 0.35);
    let (ball, after) = sum(&rig);
    ((after - before) / before * 100.0, (1.0 - ball / before) * 100.0)
}

fn momentum() -> Outcome {
    let one = [Kind::Ice, Kind::Water, Kind::Jelly].map(|k| collide(&[k]));
    let row = collide(&[Kind::Ice, Kind::Jelly]);
    Outcome {
        expected: "changes by under 1%, or 2% when ice then hits jelly".into(),
        got: format!(
            "ice {:+.2}%, water {:+.2}%, jelly {:+.2}%, ice then jelly {:+.2}%, with {:.0} to {:.0}% handed over",
            one[0].0, one[1].0, one[2].0, row.0, one[1].1, row.1
        ),
        pass: one.iter().all(|c| c.0.abs() < 1.0 && c.1 > 15.0) && row.0.abs() < 2.0 && row.1 > 50.0,
    }
}

fn heat_of(rig: &Rig) -> (f64, f64) {
    let (p, b) = rig.read();
    let grains: f64 = p.iter().map(|q| q.mass() as f64 * q.h as f64).sum();
    let bodies: f64 = b
        .iter()
        .filter(|b| b.shape != 0)
        .map(|b| b.heat_cap as f64 * b.temp as f64 + b.purse as f64)
        .sum();
    (grains + bodies, bodies)
}

fn heat_kept() -> Outcome {
    let mut s = scenes::quench(0.1);
    s.air_loss = 0.0;
    s.steam = false; // steam gives heat to the air by design
    let mut rig = Rig::new(&s);
    let (all, ball) = heat_of(&rig);
    run(&mut rig, 4.0);
    let (all2, ball2) = heat_of(&rig);
    let moved = ball - ball2;
    let mut o = within(0.0, (all2 - all) / moved * 100.0, 0.5, "% of the heat that moved");
    o.got += &format!(", after the ball gave up {:.0}% of its heat", moved / ball * 100.0);
    o
}

fn warm_bath() -> (Scene, Rig) {
    let mut s = Scene::new([12, 12, 12], 0.08);
    s.heat_speed = 5000.0;
    s.blocks.push(Block {
        kind: Kind::Ice,
        min: [0.28, 0.48, 0.28],
        max: [0.68, 0.72, 0.68],
        temp: -10.0,
    });
    s.blocks.push(Block { kind: Kind::Water, min: [0.0; 3], max: [0.96, 0.72, 0.96], temp: 40.0 });
    let rig = Rig::new(&s);
    (s, rig)
}

fn ice_melts() -> Outcome {
    let (_, mut rig) = warm_bath();
    let (p, _) = rig.read();
    let mass = |k: Kind| p.iter().filter(|q| q.is(k)).map(|q| q.mass() as f64).sum::<f64>();
    let (ice, water) = (mass(Kind::Ice), mass(Kind::Water));
    // Heat lost by the water = heat to warm, melt and warm the ice again.
    let end = (water * 40.0 - ice * (0.5 * 10.0 + 79.8)) / (water + ice);
    run(&mut rig, 25.0);
    let (p, _) = rig.read();
    let left = p.iter().filter(|q| q.is(Kind::Ice)).count();
    let t = p.iter().map(|q| (q.h - FUSION) as f64 * q.mass() as f64).sum::<f64>()
        / p.iter().map(|q| q.mass() as f64).sum::<f64>();
    let spread = p.iter().map(|q| ((q.h - FUSION) as f64 - t).abs()).fold(0.0, f64::max);
    let mut o = within(end, t, 0.2, "C");
    o.got += &format!(", {left} bits of ice left, no water more than {spread:.1} C off");
    o.pass &= left == 0;
    o
}

fn heat_off() -> Outcome {
    let (_, mut rig) = warm_bath();
    rig.sim.set_heat_speed(0.0);
    let before = ice_mass(&rig);
    run(&mut rig, 4.0);
    within(0.0, ((before - ice_mass(&rig)) / before * 100.0) as f64, 0.1, "% melted")
}

fn waterline() -> Outcome {
    let (s, mut rig) = warm_bath();
    rig.sim.set_heat_speed(0.0);
    // The waterline beside the ice, as the depth of water standing in the
    // ring of cells around it. (Reading the top of the surface instead would
    // mostly measure ripples.)
    let level = |rig: &mut Rig| {
        let mut sum = 0.0;
        for _ in 0..12 {
            run(rig, 0.1);
            let (p, _) = rig.read();
            let mut water = 0.0;
            for q in p.iter().filter(|q| q.is(Kind::Water)) {
                let out = |k: usize| (q.x[k] - 0.48).abs();
                if out(0).max(out(2)) > 0.24 {
                    water += q.mass() as f64 * (1.0 + 2.5e-4 * (q.h - FUSION) as f64);
                }
            }
            let ring = 0.96_f64.powi(2) - 0.48_f64.powi(2);
            sum += water * (s.h as f64).powi(3) / ring;
        }
        sum / 12.0
    };
    run(&mut rig, 2.0);
    let before = level(&mut rig);
    rig.sim.set_heat_speed(5000.0);
    run(&mut rig, 25.0);
    let after = level(&mut rig);
    let mut o = within(0.0, (after - before) * 1000.0, 0.25 * 80.0, "mm of rise");
    o.got += ", where one grid cell is 80 mm and losing the meltwater would be -38";
    o
}

/// Lets a column slump, then averages its slope over two seconds, since water
/// is still sloshing by then.
fn slump(kind: Kind, flooded: bool) -> f64 {
    let mut s = Scene::new([40, 18, 8], 0.06);
    if flooded {
        for (min, max) in
            [([0.6, 0.0, 0.0], [2.4, 0.78, 0.48]), ([0.0, 0.6, 0.0], [0.6, 0.78, 0.48])]
        {
            s.blocks.push(Block { kind: Kind::Water, min, max, temp: 20.0 });
        }
    }
    s.blocks.push(Block { kind, min: [0.0; 3], max: [0.6, 0.6, 0.48], temp: 20.0 });
    let mut rig = Rig::new(&s);
    run(&mut rig, 3.0);
    let mut sum = 0.0;
    for _ in 0..20 {
        run(&mut rig, 0.1);
        let (p, _) = rig.read();
        // Nine tenths of the way up the material standing in a slice.
        let top = |lo: f32, hi: f32| {
            let mut y: Vec<f32> = p
                .iter()
                .filter(|q| q.is(kind) && q.x[0] >= lo && q.x[0] < hi)
                .map(|q| q.x[1])
                .collect();
            y.sort_by(f32::total_cmp);
            y.get(y.len() * 9 / 10).copied().unwrap_or(0.0)
        };
        let (a, b) = (top(0.06, 0.18), top(0.66, 0.78));
        sum += ((a - b) / 0.6).atan().to_degrees() as f64;
    }
    sum / 20.0
}

fn sand_slope() -> Outcome {
    let (sand, sunk, water) =
        (slump(Kind::Sand, false), slump(Kind::Sand, true), slump(Kind::Water, false));
    Outcome {
        expected: "sand steeper than 12 degrees, 8 under water, water flatter than 5".into(),
        got: format!("sand {sand:.1} degrees, {sunk:.1} under water, water {water:.1}"),
        pass: sand > 12.0 && sunk > 8.0 && water.abs() < 5.0,
    }
}

/// Points a tool straight down at x, z (metres from the tank corner).
fn point(rig: &mut Rig, tool: Tool, x: f32, z: f32, tip: f32, start: bool) {
    // Leaning the ray is how the cursor steers something it holds.
    let ro = [x, 2.5 - tip, z];
    rig.sim.press(tool, ro, [0.0, -1.0, 0.0], [0.0; 3], start);
}

fn tool_grab() -> Outcome {
    let mut s = pool([16, 24, 16], 0.08, 0.96, 20.0);
    s.solids.push(Solid::crate_box([0.18, 0.18, 0.18], [0.64, 1.0, 0.64], 0.45));
    let mut rig = Rig::new(&s);
    run(&mut rig, 1.0);
    let y = |rig: &Rig| rig.bodies()[0].pos[1];
    let afloat = y(&rig);
    point(&mut rig, Tool::Push, 0.64, 0.64, 0.0, true);
    for i in 0..60 {
        run(&mut rig, 1.0 / 60.0);
        point(&mut rig, Tool::Push, 0.64, 0.64, 0.55 * (i as f32 / 40.0).min(1.0), false);
    }
    let held = y(&rig);
    rig.sim.release();
    run(&mut rig, 1.5);
    let after = y(&rig);
    Outcome {
        expected: "held at least 0.3 m down, back within 0.08 m".into(),
        got: format!("{afloat:.2} m afloat, {held:.2} m held, {after:.2} m let go"),
        pass: afloat - held > 0.3 && (after - afloat).abs() < 0.08,
    }
}

fn ice_mass(rig: &Rig) -> f32 {
    rig.read().0.iter().filter(|q| q.is(Kind::Ice)).map(|q| q.mass()).sum()
}

fn tool_freeze() -> Outcome {
    let mut rig = Rig::new(&pool([16, 18, 16], 0.08, 0.96, 15.0));
    run(&mut rig, 0.2);
    let hold = |rig: &mut Rig, tool: Tool, seconds: f32| {
        point(rig, tool, 0.64, 0.64, 0.0, true);
        for _ in 0..(seconds * 60.0) as u32 {
            run(rig, 1.0 / 60.0);
            point(rig, tool, 0.64, 0.64, 0.0, false);
        }
        rig.sim.release();
    };
    hold(&mut rig, Tool::Freeze, 6.0);
    let made = ice_mass(&rig);
    run(&mut rig, 1.0);
    let (p, _) = rig.read();
    let ice: Vec<_> = p.iter().filter(|q| q.is(Kind::Ice)).collect();
    let coldest = ice.iter().map(|q| q.h / 0.5).fold(0.0, f32::min);
    let y = ice.iter().map(|q| q.x[1]).sum::<f32>() / ice.len().max(1) as f32;
    let fast = p.iter().map(|q| q.v.iter().map(|v| v * v).sum::<f32>().sqrt()).fold(0.0, f32::max);
    hold(&mut rig, Tool::Heat, 5.0);
    let left = ice_mass(&rig);
    Outcome {
        expected: "over 15 cells of ice, floating, no colder than -45 C, then under a third of it"
            .into(),
        got: format!(
            "{made:.0} cells at {y:.2} m, {coldest:.0} C, fastest thing {fast:.1} m/s, then {left:.0}"
        ),
        pass: made > 15.0 && y > 0.6 && coldest > -45.0 && fast < 3.0 && left < made / 3.0,
    }
}

/// A ball at rest in a small tub, made cold as the inspector does it. What its
/// cold does not use up on cooling the water has to turn up as ice, and the ice
/// as pieces that move.
fn cold_steel() -> Outcome {
    let h = 0.04;
    let mut s = pool([16, 18, 16], h, 0.56, 1.0);
    s.heat_speed = 60.0;
    s.solids.push(Solid::steel_ball(0.2, [0.32, 0.21, 0.32], 1.0));
    let mut rig = Rig::new(&s);
    run(&mut rig, 0.2);
    let water: f32 = rig.read().0.iter().map(|q| q.mass()).sum();
    let mut cold = rig.sim.solid(0).unwrap();
    cold.temp = -60.0;
    rig.sim.change_solid(&rig.queue, 0, &cold);
    run(&mut rig, 12.0);
    let b = rig.bodies();
    // In cells of water and degrees, like the engine: all the water has 1 to
    // lose, and what freezes 334 / 4.186 more.
    let given = b[0].mass * 0.117 * (b[0].temp + 60.0);
    let due = (given - water) / 79.8;
    let ice = ice_mass(&rig);
    let moving: f32 = rig.grains().iter().map(|g| g.mass).sum();
    let kg = 1000.0 * h.powi(3);
    Outcome {
        expected: format!("{:.1} kg of ice (within 20%, as some of the cold ends in slush), all of it in pieces (within 5%)", due * kg),
        got: format!("{:.1} kg, {:.1} kg of it in pieces, ball at {:.1} C", ice * kg, moving * kg, b[0].temp),
        pass: due > 5.0 && (ice / due - 1.0).abs() < 0.2 && (moving / ice - 1.0).abs() < 0.05,
    }
}

/// A steel ball on the floor of a pool, frozen into ice through the water. The
/// ice can lift it once it pushes more water aside than the two weigh.
fn ice_lifts() -> Outcome {
    let mut s = pool([24, 16, 20], 0.1, 1.0, 2.0);
    let (r, start) = (0.06_f32, 0.065);
    s.solids.push(Solid::steel_ball(r, [1.2, start, 1.0], 2.0));
    let mut rig = Rig::new(&s);
    rig.sim.set_tool_radius(0.22);
    run(&mut rig, 0.2);
    let ball = 4.0 / 3.0 * std::f32::consts::PI * r.powi(3) * 1000.0;
    let needed = ball * (7.85 - 1.0) * 0.917 / (1.0 - 0.917);
    let eye = [1.2, 2.1, 4.6];
    let (mut early, mut late, mut ice) = (0.0_f32, 0.0, 0.0);
    for i in 0..72 {
        let to = rig.bodies()[0].pos;
        let d = [0, 1, 2].map(|k| to[k] - eye[k]);
        let l = d.iter().map(|v| v * v).sum::<f32>().sqrt();
        if ice < 1.4 * needed {
            rig.sim.press(Tool::Freeze, eye, d.map(|v| v / l), [0.0; 3], i == 0);
        } else {
            rig.sim.release();
        }
        run(&mut rig, 0.25);
        // Only the piece that has hold of the ball counts, not what broke off.
        ice = rig.grains().iter().map(|g| g.cmass).fold(0.0, f32::max);
        if rig.bodies()[0].grip > 0.0 {
            ice -= rig.bodies()[0].mass;
        }
        late = rig.bodies()[0].pos[1] - start;
        if ice < 0.8 * needed {
            early = early.max(late);
        }
    }
    Outcome {
        expected: format!(
            "on the floor (within a quarter cell) under {:.0} kg of ice, clear of it by over 0.05 m with 1.4 times the {needed:.0} kg it takes",
            0.8 * needed
        ),
        got: format!("{early:.3} m up at first, {late:.2} m up with {ice:.0} kg"),
        pass: early < 0.025 && late > 0.05 && ice > 1.3 * needed,
    }
}

fn no_runaway() -> Outcome {
    let (mut worst, mut place) = (0.0_f32, String::new());
    let mut fine = true;
    for name in scenes::NAMES {
        for h in [0.12, 0.1, 0.075] {
            let mut rig = Rig::new(&scenes::by_name(name, h).unwrap()).thrifty();
            for part in 0..32 {
                run(&mut rig, 0.25);
                for q in &rig.read().0 {
                    fine &= q.x.iter().chain(&q.v).all(|v| v.is_finite());
                    let v = q.v.iter().map(|v| v * v).sum::<f32>().sqrt();
                    if v > worst {
                        worst = v;
                        let t = (part + 1) as f32 * 0.25;
                        place = format!("{name} at {:.0} mm, {t:.2} s", h * 1000.0);
                    }
                }
            }
        }
    }
    Outcome {
        expected: "nothing faster than 12 m/s".into(),
        got: format!("{worst:.1} m/s ({place}), {}", if fine { "all finite" } else { "NaN" }),
        pass: fine && worst < 12.0,
    }
}

/// Some cards (NVIDIA under Direct3D, for one) cut half-precision numbers short
/// where others round to the nearest. Jelly once blew up on those, and only on
/// fine grids. So: imitate the cutting, on finer grids, with uneven frames.
fn rough_rounding() -> Outcome {
    let (mut worst, mut late, mut fine) = (0.0_f32, 0.0_f32, true);
    for (name, h) in [("materials", 0.05), ("floaters", 0.06)] {
        let mut s = scenes::by_name(name, h).unwrap();
        s.capacity = 400_000;
        let mut rig = Rig::rough(&s);
        for f in 0..240 {
            if name == "floaters" && f == 20 {
                for (kind, x) in [(Kind::Jelly, 0.5), (Kind::Sand, 1.5)] {
                    let block =
                        Block { kind, min: [x, 1.6, 0.5], max: [x + 0.5, 2.0, 1.0], temp: 20.0 };
                    assert!(rig.sim.add_block(&rig.queue, &block));
                }
            }
            rig.advance([1.0, 0.65, 2.0, 1.0, 0.8, 1.3, 2.0][f % 7] / 60.0);
            if f % 24 != 23 {
                continue;
            }
            for q in &rig.read().0 {
                fine &= q.x.iter().chain(&q.v).all(|v| v.is_finite());
                let v = q.v.iter().map(|v| v * v).sum::<f32>().sqrt();
                worst = worst.max(v);
                if f > 190 && q.is(Kind::Jelly) {
                    late = late.max(v);
                }
            }
        }
    }
    Outcome {
        expected: "nothing faster than 12 m/s, jelly under 1.5 m/s once settled".into(),
        got: format!(
            "{worst:.1} m/s, jelly {late:.2} m/s, {}",
            if fine { "all finite" } else { "NaN" }
        ),
        pass: fine && worst < 12.0 && late < 1.5,
    }
}

fn drop_in() -> Outcome {
    let mut s = pool([22, 26, 18], 0.08, 0.8, 20.0);
    s.capacity = 60_000;
    s.steam = true;
    s.heat_speed = 60.0;
    let mut rig = Rig::new(&s);
    run(&mut rig, 0.2);
    let block =
        |kind, x: f32, temp| Block { kind, min: [x, 1.36, 0.48], max: [x + 0.4, 1.68, 0.88], temp };
    for (kind, x, temp) in
        [(Kind::Ice, 0.08, -12.0), (Kind::Sand, 0.64, 20.0), (Kind::Jelly, 1.2, 20.0)]
    {
        assert!(rig.sim.add_block(&rig.queue, &block(kind, x, temp)));
    }
    let q = rig.queue.clone();
    rig.sim.add_solid(&q, &Solid::steel_ball(0.18, [0.9, 1.85, 1.1], 1050.0));
    // Long enough for the ice, which plunges deep, to come back up.
    run(&mut rig, 5.0);
    let (p, b) = rig.read();
    let y = |k: Kind| {
        let v: Vec<_> = p.iter().filter(|q| q.is(k)).map(|q| q.x[1]).collect();
        v.iter().sum::<f32>() / v.len().max(1) as f32
    };
    let fine = p.iter().all(|q| q.x.iter().chain(&q.v).all(|v| v.is_finite()));
    let (ice, sand, ball) = (y(Kind::Ice), y(Kind::Sand), b[0].pos[1]);
    Outcome {
        expected: "ice on top, sand and ball on the floor, nothing broken".into(),
        got: format!(
            "ice {ice:.2} m, sand {sand:.2} m, ball {ball:.2} m at {:.0} C, {}",
            b[0].temp,
            if fine { "all finite" } else { "NaN" }
        ),
        pass: fine && ice > 0.6 && sand < 0.35 && ball < 0.35 && b[0].temp < 1045.0,
    }
}
