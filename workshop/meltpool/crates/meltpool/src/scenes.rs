//! Ready-made scenes. `h` is the cell size in metres: smaller is finer and
//! slower.

use crate::camera::Camera;
use crate::scene::{Block, Drain, Hinge, Hold, Scene, Solid, Tap};
use crate::shape::Shape;
use crate::types::Kind;
use std::f32::consts::FRAC_PI_2;

const TANK: [f32; 3] = [3.6, 2.4, 2.0];

/// Cell sizes to choose from, in metres, from 37 thousand particles to four
/// million. The last few are for strong graphics cards.
pub const SIZES: [f32; 8] = [0.12, 0.1, 0.075, 0.06, 0.05, 0.04, 0.0333, 0.025];

fn tank(h: f32) -> (Scene, [f32; 3]) {
    let s = Scene::new(TANK.map(|x| (x / h).round() as u32), h);
    let size = s.size();
    (s, size)
}

/// Rounds a length to whole half-cells, so blocks meet without gaps.
fn snap(x: f32, h: f32) -> f32 {
    (x * 2.0 / h).round() * h / 2.0
}

fn block(kind: Kind, min: [f32; 3], max: [f32; 3], temp: f32, h: f32) -> Block {
    Block { kind, min: min.map(|x| snap(x, h)), max: max.map(|x| snap(x, h)), temp }
}

/// A red-hot steel ball held over a slab of ice floating in a pool.
pub fn quench(h: f32) -> Scene {
    let (mut s, [w, _, d]) = tank(h);
    let level = 1.1;
    let (half, thick) = ([0.78, 0.56], 0.42);
    let base = level - 0.917 * thick;
    let (cx, cz) = (w * 0.5, d * 0.5);
    s.blocks.push(block(
        Kind::Ice,
        [cx - half[0], base, cz - half[1]],
        [cx + half[0], base + thick, cz + half[1]],
        -12.0,
        h,
    ));
    s.blocks.push(block(Kind::Water, [0.0; 3], [w, level, d], 18.0, h));
    s.solids.push(Solid::steel_ball(0.24, [cx + 0.12, 1.95, cz + 0.05], 1050.0));
    s.toughness = 2.2;
    s.heat_speed = 60.0;
    s.air_loss = 15.0;
    s.steam = true;
    s
}

/// Bodies of rising density dropped in a pool. Each settles where Archimedes
/// says it should.
pub fn floaters(h: f32) -> Scene {
    let (mut s, [w, _, d]) = tank(h);
    s.blocks.push(block(Kind::Water, [0.0; 3], [w, 1.1, d], 20.0, h));
    for (i, density) in [0.12_f32, 0.35, 0.6, 0.85].into_iter().enumerate() {
        let x = w * (0.16 + 0.2 * i as f32);
        let mut c = Solid::crate_box([0.2; 3], [x, 1.45 + 0.12 * i as f32, d * 0.36], density);
        // Darker wood is denser.
        let k = 1.25 - density;
        c.color = [0.70 * k, 0.45 * k, 0.24 * k];
        c.turn = [0.2, 0.5 * i as f32, 0.15];
        s.solids.push(c);
    }
    s.solids.push(Solid {
        shape: Shape::Ring { r: 0.33, tube: 0.10 },
        density: 0.18,
        look: 0,
        color: [0.86, 0.2, 0.12],
        turn: [0.5, 0.0, 0.3],
        ..Solid::crate_box([0.1; 3], [w * 0.62, 1.6, d * 0.72], 0.2)
    });
    s.solids.push(Solid::steel_ball(0.17, [w * 0.88, 1.8, d * 0.5], 20.0));
    s
}

/// The same ball dropped on water, ice, sand and jelly.
pub fn materials(h: f32) -> Scene {
    let (mut s, [w, _, d]) = tank(h);
    let step = w / 4.0;
    for (i, kind) in [Kind::Water, Kind::Ice, Kind::Sand, Kind::Jelly].into_iter().enumerate() {
        let x = step * (i as f32 + 0.5);
        let temp = if kind == Kind::Ice { -12.0 } else { 20.0 };
        s.blocks.push(block(
            kind,
            [x - 0.32, 0.0, d * 0.5 - 0.42],
            [x + 0.32, 0.72, d * 0.5 + 0.42],
            temp,
            h,
        ));
        let mut b = Solid::steel_ball(0.17, [x, 1.75, d * 0.5], 20.0);
        b.density = 3.0;
        s.solids.push(b);
    }
    s
}

/// A wall of water let go at a stack of crates and a heap of sand.
pub fn flood(h: f32) -> Scene {
    let (mut s, [w, _, d]) = tank(h);
    s.blocks.push(block(Kind::Water, [0.0; 3], [w * 0.30, 1.7, d], 20.0, h));
    s.blocks.push(block(
        Kind::Sand,
        [w * 0.80, 0.0, d * 0.12],
        [w * 0.97, 0.55, d * 0.88],
        20.0,
        h,
    ));
    let half = 0.19;
    let mut put = |x: f32, row: f32, z: f32| {
        let mut c =
            Solid::crate_box([half; 3], [x, half + row * 2.0 * half + 0.005 * row, z], 0.45);
        c.turn = [0.0, 0.1 * (z - 1.0) + 0.05 * row, 0.0];
        s.solids.push(c);
    };
    for z in [0.30, 0.50, 0.70] {
        put(w * 0.58, 0.0, d * z);
    }
    for z in [0.40, 0.60] {
        put(w * 0.58, 1.0, d * z);
    }
    put(w * 0.58, 2.0, d * 0.5);
    s
}

/// Lava let go over a shallow pool with a sandy beach.
pub fn lava(h: f32) -> Scene {
    let (mut s, [w, _, d]) = tank(h);
    let (cz, r) = (d * 0.5, 0.42);
    s.blocks.push(block(Kind::Lava, [w * 0.16, 1.25, cz - r], [w * 0.40, 1.95, cz + r], 1190.0, h));
    s.blocks.push(block(Kind::Sand, [w * 0.76, 0.0, 0.0], [w, 0.62, d], 20.0, h));
    s.blocks.push(block(Kind::Water, [0.0; 3], [w * 0.76, 0.55, d], 18.0, h));
    s.heat_speed = 60.0;
    s.air_loss = 15.0;
    s.steam = true;
    s
}

/// Oil, water and honey let go side by side, to sort themselves out.
pub fn layers(h: f32) -> Scene {
    let (mut s, [w, _, d]) = tank(h);
    s.blocks.push(block(Kind::Oil, [0.0; 3], [w * 0.30, 1.1, d], 20.0, h));
    s.blocks.push(block(Kind::Water, [w * 0.30, 0.0, 0.0], [w * 0.72, 0.8, d], 20.0, h));
    let (a, b) = ([w * 0.76, 0.9, d * 0.28], [w * 0.95, 1.8, d * 0.72]);
    s.blocks.push(block(Kind::Honey, a, b, 20.0, h));
    s.solids.push(Solid::steel_ball(0.15, [w * 0.55, 1.9, d * 0.5], 20.0));
    // Sinks in oil, floats on water; sinks in water, floats on honey.
    for (x, density, color) in [(0.12, 0.96, [0.75, 0.16, 0.10]), (0.42, 1.2, [0.10, 0.30, 0.62])] {
        let mut b = Solid::steel_ball(0.14, [w * x, 1.75, d * 0.42], 20.0);
        (b.density, b.color, b.look) = (density, color, 0);
        s.solids.push(b);
    }
    s
}

/// A stack of crates over a red-hot ball, in a puddle.
pub fn bonfire(h: f32) -> Scene {
    let (mut s, [w, _, d]) = tank(h);
    s.blocks.push(block(Kind::Water, [0.0; 3], [w, 0.12, d], 20.0, h));
    let (cx, cz) = (w * 0.42, d * 0.5);
    let mut plinth = Solid::crate_box([0.55, 0.12, 0.5], [cx, 0.12, cz], 2.4);
    (plinth.look, plinth.color, plinth.hold) = (0, [0.42, 0.41, 0.40], Hold::Fixed);
    s.solids.push(plinth);
    s.solids.push(Solid::steel_ball(0.12, [cx, 0.36, cz], 950.0));
    let mut put = |x: f32, y: f32, z: f32, half: [f32; 3], turn: f32| {
        let mut c = Solid::crate_box(half, [cx + x, y, cz + z], 0.45);
        c.turn = [0.0, turn, 0.0];
        s.solids.push(c);
    };
    let log = [0.40, 0.055, 0.055];
    for (i, y) in [0.296, 0.408, 0.520, 0.632].into_iter().enumerate() {
        for side in [-1.0, 1.0] {
            let a = i as f32 % 2.0;
            let off = side * 0.20;
            put(off * a, y, off * (1.0 - a), log, a * FRAC_PI_2);
        }
    }
    put(1.05, 0.31, 0.2, [0.19; 3], 0.3);
    s.heat_speed = 60.0;
    s.air_loss = 15.0;
    s.steam = true;
    s
}

fn wood(shape: Shape, pos: [f32; 3], density: f32) -> Solid {
    Solid { shape, ..Solid::crate_box([0.1; 3], pos, density) }
}

fn stone(half: [f32; 3], pos: [f32; 3]) -> Solid {
    let mut s = Solid::crate_box(half, pos, 2.5);
    (s.look, s.color, s.hold) = (3, [0.44, 0.43, 0.41], Hold::Fixed);
    s
}

/// A tap over a water wheel, and a drain for what has done its work.
pub fn mill(h: f32) -> Scene {
    let (mut s, [w, _, d]) = tank(h);
    let cz = d * 0.5;
    s.blocks.push(block(Kind::Water, [0.0; 3], [w, 0.24, d], 18.0, h));
    let (r, half) = (0.55, 0.20);
    let at = [w * 0.45, 0.98, cz];
    let mut wheel = wood(Shape::Wheel { r, half }, at, 0.6);
    wheel.turn = [FRAC_PI_2, 0.0, 0.0];
    let hinge = Hinge { at, axis: [0.0, 0.0, 1.0], on: None, speed: 0.0, torque: 0.0 };
    wheel.hold = Hold::Hinge(hinge);
    s.solids.push(wheel);
    // Posts for the axle.
    for side in [-1.0, 1.0] {
        s.solids.push(stone([0.07, 0.52, 0.06], [at[0], 0.52, cz + side * (half + 0.14)]));
    }
    s.taps.push(Tap {
        kind: Kind::Water,
        temp: 18.0,
        pos: [at[0] + 0.34, 2.2, cz],
        dir: [0.0, -1.0, 0.0],
        radius: 0.11,
        speed: 1.6,
    });
    s.drains.push(Drain { pos: [w - 0.3, 0.0, cz], radius: 0.16 });
    let mut c = Solid::crate_box([0.12; 3], [w * 0.80, 0.4, d * 0.7], 0.4);
    c.turn = [0.0, 0.4, 0.0];
    s.solids.push(c);
    s
}

/// A paddle boat with two motors, among floes and crates.
pub fn boat(h: f32) -> Scene {
    let (mut s, [w, _, d]) = tank(h);
    let level = 0.9;
    let at = [w * 0.26, level + 0.12, d * 0.5];
    let half = [0.46, 0.17, 0.25];
    s.solids.push(wood(Shape::Basin { half }, at, 0.45));
    let (r, wide) = (0.25, 0.07);
    for side in [-1.0, 1.0] {
        let p = [at[0], at[1] + 0.06, at[2] + side * (half[2] + wide + 0.07)];
        let mut wheel = wood(Shape::Wheel { r, half: wide }, p, 0.4);
        wheel.turn = [FRAC_PI_2, 0.0, 0.0];
        wheel.color = [0.62, 0.16, 0.10];
        wheel.hold = Hold::Hinge(Hinge {
            at: p,
            axis: [0.0, 0.0, 1.0],
            on: Some(0),
            speed: -7.0,
            torque: 14.0,
        });
        s.solids.push(wheel);
    }
    for (x, z, y) in [(0.62, 0.25, 0.4), (0.80, 0.62, 1.1)] {
        let mut c = Solid::crate_box([0.13; 3], [w * x, level + 0.15, d * z], 0.35);
        c.turn = [0.0, y, 0.0];
        s.solids.push(c);
    }
    let floe = |x: f32, z: f32, a: f32, b: f32| {
        block(Kind::Ice, [x - a, level - 0.13, z - b], [x + a, level + 0.02, z + b], -10.0, h)
    };
    s.blocks.push(floe(w * 0.60, d * 0.70, 0.26, 0.22));
    s.blocks.push(floe(w * 0.86, d * 0.24, 0.24, 0.20));
    s.blocks.push(block(Kind::Water, [0.0; 3], [w, level, d], 4.0, h));
    s
}

/// A fan, a raft with a sail, and a fire the wind leans on.
pub fn wind(h: f32) -> Scene {
    let (mut s, [w, _, d]) = tank(h);
    let level = 0.62;
    s.blocks.push(block(Kind::Water, [0.0; 3], [w, level, d], 18.0, h));
    let mut fan = wood(Shape::Fan { r: 0.42, half: 0.11 }, [0.34, 1.22, d * 0.42], 1.0);
    (fan.look, fan.color) = (0, [0.16, 0.30, 0.36]);
    (fan.hold, fan.wind) = (Hold::Fixed, 7.0);
    fan.turn = [0.0, 0.0, -FRAC_PI_2];
    s.solids.push(fan);
    s.solids.push(stone([0.07, 0.40, 0.07], [0.34, 0.40, d * 0.42]));
    let raft = [1.1, level + 0.05, d * 0.42];
    s.solids.push(wood(Shape::Box { half: [0.34, 0.06, 0.24] }, raft, 0.35));
    let mut sail = Solid::crate_box([0.02, 0.30, 0.24], [raft[0], raft[1] + 0.40, raft[2]], 0.12);
    (sail.look, sail.color, sail.hold) = (0, [0.86, 0.83, 0.74], Hold::Locked { to: 2 });
    s.solids.push(sail);
    s.heat_speed = 60.0;
    s.air_loss = 15.0;
    s.steam = true;
    s
}

/// Nothing at all, to build in.
pub fn empty(h: f32) -> Scene {
    let (mut s, _) = tank(h);
    s.heat_speed = 60.0;
    s.air_loss = 15.0;
    s.steam = true;
    s
}

/// Scene names, in the order they should be offered.
pub const NAMES: [&str; 11] = [
    "quench",
    "lava",
    "bonfire",
    "mill",
    "boat",
    "layers",
    "wind",
    "flood",
    "floaters",
    "materials",
    "empty",
];

pub fn by_name(name: &str, h: f32) -> Option<Scene> {
    Some(match name {
        "quench" => quench(h),
        "floaters" => floaters(h),
        "materials" => materials(h),
        "flood" => flood(h),
        "lava" => lava(h),
        "layers" => layers(h),
        "bonfire" => bonfire(h),
        "mill" => mill(h),
        "boat" => boat(h),
        "wind" => wind(h),
        "empty" => empty(h),
        _ => return None,
    })
}

/// A camera that frames the whole tank.
pub fn camera(s: &Scene) -> Camera {
    let [w, _, d] = s.size();
    Camera {
        target: [w * 0.5, 0.92, d * 0.5],
        yaw: 0.42,
        pitch: 0.30,
        distance: 5.0,
        fov: 0.66,
        lift: 0.0,
    }
}
