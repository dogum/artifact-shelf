//! What is in the tank when the clock starts.

use crate::shape::Shape;
use crate::types::*;
use crate::voxels::Voxels;
use bytemuck::Zeroable;
use std::collections::BTreeMap;

/// Scenes are built from this many pieces of ice and rock at most. The rest
/// are for whatever freezes by itself. Mirrored in heat.wgsl.
pub(crate) const GRAIN_LIMIT: usize = 400;

/// A box of particles.
#[derive(Clone, Copy, Debug)]
pub struct Block {
    pub kind: Kind,
    pub min: [f32; 3],
    pub max: [f32; 3],
    /// Degrees C.
    pub temp: f32,
}

/// How a rigid body is held.
#[derive(Clone, Copy, Debug, PartialEq, Default)]
pub enum Hold {
    #[default]
    Free,
    /// Does not move at all.
    Fixed,
    /// Turns about an axis through a point.
    Hinge(Hinge),
    /// Moves with another body as one.
    Locked { to: usize },
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Hinge {
    /// In the room, metres, as things are placed at the start.
    pub at: [f32; 3],
    pub axis: [f32; 3],
    /// Another body it hangs on; nothing means the room.
    pub on: Option<usize>,
    /// Speed the motor wants, radians a second.
    pub speed: f32,
    /// The most the motor can turn with, N m. 0: it turns freely.
    pub torque: f32,
}

/// A rigid body.
#[derive(Clone, Copy, Debug)]
pub struct Solid {
    pub shape: Shape,
    pub pos: [f32; 3],
    /// Rotation axis times angle, radians.
    pub turn: [f32; 3],
    pub vel: [f32; 3],
    /// Density relative to water.
    pub density: f32,
    pub temp: f32,
    /// Specific heat relative to water.
    pub heat_cap: f32,
    /// Heat exchange multiplier; 0 makes a perfect insulator.
    pub exchange: f32,
    pub color: [f32; 3],
    /// 0 painted, 1 steel, 2 wood, 3 stone. Wood burns.
    pub look: u32,
    pub hold: Hold,
    /// How fast it blows, if it is a fan, m/s.
    pub wind: f32,
}

impl Solid {
    pub fn steel_ball(r: f32, pos: [f32; 3], temp: f32) -> Self {
        Self {
            shape: Shape::Sphere { r },
            pos,
            turn: [0.0; 3],
            vel: [0.0; 3],
            density: 7.85,
            temp,
            heat_cap: 0.117,
            exchange: 1.0,
            color: [0.42, 0.43, 0.45],
            look: 1,
            hold: Hold::Free,
            wind: 0.0,
        }
    }

    pub fn crate_box(half: [f32; 3], pos: [f32; 3], density: f32) -> Self {
        Self {
            shape: Shape::Box { half },
            pos,
            turn: [0.0; 3],
            vel: [0.0; 3],
            density,
            temp: 20.0,
            heat_cap: 0.4,
            exchange: 0.0,
            color: [0.62, 0.40, 0.20],
            look: 2,
            hold: Hold::Free,
            wind: 0.0,
        }
    }

    /// As the shaders have it. `all` are the bodies it may hang on.
    pub(crate) fn body(&self, h: f32, all: &[Solid]) -> Body {
        let cells = 1.0 / (h * h * h);
        let (shape, dims) = self.shape.code();
        let (volume, unit) = self.shape.weigh(h);
        let radius = match self.shape {
            Shape::Sphere { r } => r,
            Shape::Ring { r, tube } => r + tube,
            _ => self.shape.half_box(h).iter().map(|x| x * x).sum::<f32>().sqrt(),
        };
        let mass = self.density * volume * cells;
        let rot = quat(self.turn);
        let mut b = Body {
            pos: self.pos,
            shape,
            vel: self.vel,
            mass,
            rot,
            spin: [0.0; 3],
            radius,
            dims,
            temp: self.temp,
            inertia: unit.map(|i| i * mass),
            heat_cap: mass * self.heat_cap,
            density: self.density,
            exchange: self.exchange,
            purse: 0.0,
            wind: self.wind,
            color: self.color,
            look: self.look,
            pivot: [0.0; 3],
            hold: 0,
            arm: [0.0; 3],
            mate: -1,
            axle: [0.0, 1.0, 0.0],
            motor: 0.0,
            axis: [0.0, 1.0, 0.0],
            torque: 0.0,
            fuel: if self.look == 2 { 1.0 } else { -1.0 },
            burn: 0.0,
            twist: 0.0,
            depth: if self.look == 2 {
                1000.0 * self.density * volume / self.shape.skin(h).max(1e-6)
            } else {
                self.shape.skin(h)
            },
            patches: 0.0,
            grip: 0.0,
            grip_area: 0.0,
            spare: 0.0,
        };
        let (at, axis, on, speed, torque) = match self.hold {
            Hold::Free => return b,
            Hold::Fixed => {
                b.hold = 1;
                return b;
            }
            Hold::Hinge(j) => (j.at, j.axis, j.on, j.speed, j.torque),
            Hold::Locked { to } => (self.pos, [0.0, 1.0, 0.0], Some(to), 0.0, 0.0),
        };
        let l = axis.iter().map(|x| x * x).sum::<f32>().sqrt().max(1e-6);
        let axis = axis.map(|x| x / l);
        let away = |a: [f32; 3], b: [f32; 3]| std::array::from_fn(|k| a[k] - b[k]);
        b.hold = if matches!(self.hold, Hold::Hinge(_)) { 2 } else { 3 };
        b.arm = unturn(rot, away(at, self.pos));
        b.axle = unturn(rot, axis);
        b.motor = speed;
        b.torque = torque * cells * 1e-3;
        (b.pivot, b.axis) = (at, axis);
        if let Some((i, mate)) = on.and_then(|i| Some((i, all.get(i)?))) {
            let q = quat(mate.turn);
            b.mate = i as i32;
            b.pivot = unturn(q, away(at, mate.pos));
            b.axis = unturn(q, axis);
        } else if b.hold == 3 {
            b.hold = 1;
        }
        b
    }

    /// Distance from a point of the room to the surface, negative inside.
    pub fn distance(&self, p: [f32; 3], h: f32) -> f32 {
        let r = std::array::from_fn(|k| p[k] - self.pos[k]);
        self.shape.distance(unturn(quat(self.turn), r), h)
    }
}

/// Rotation axis times angle, as a quaternion.
pub(crate) fn quat(turn: [f32; 3]) -> [f32; 4] {
    let angle = turn.iter().map(|x| x * x).sum::<f32>().sqrt();
    let s = if angle > 1e-6 { (angle / 2.0).sin() / angle } else { 0.5 };
    [turn[0] * s, turn[1] * s, turn[2] * s, (angle / 2.0).cos()]
}

/// And back.
pub fn turn_of(q: [f32; 4]) -> [f32; 3] {
    let sign = if q[3] < 0.0 { -1.0 } else { 1.0 };
    let s = (q[0] * q[0] + q[1] * q[1] + q[2] * q[2]).sqrt();
    let k = if s > 1e-6 { 2.0 * s.atan2(q[3] * sign) / s * sign } else { 2.0 * sign };
    [q[0] * k, q[1] * k, q[2] * k]
}

pub(crate) fn turned(q: [f32; 4], v: [f32; 3]) -> [f32; 3] {
    let cross = |a: [f32; 3], b: [f32; 3]| {
        [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]]
    };
    let u = [q[0], q[1], q[2]];
    let t = cross(u, v).map(|x| 2.0 * x);
    let c = cross(u, t);
    std::array::from_fn(|k| v[k] + q[3] * t[k] + c[k])
}

pub(crate) fn unturn(q: [f32; 4], v: [f32; 3]) -> [f32; 3] {
    turned([-q[0], -q[1], -q[2], q[3]], v)
}

/// Pours something in for as long as it is there.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Tap {
    pub kind: Kind,
    pub temp: f32,
    pub pos: [f32; 3],
    pub dir: [f32; 3],
    pub radius: f32,
    /// How fast it comes out, m/s.
    pub speed: f32,
}

/// Whatever comes this close goes.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Drain {
    pub pos: [f32; 3],
    pub radius: f32,
}

#[derive(Clone, Debug)]
pub struct Scene {
    /// Size of the tank in cells.
    pub cells: [u32; 3],
    /// Cell size, metres.
    pub h: f32,
    pub gravity: f32,
    /// Heat runs this many times faster than motion.
    pub heat_speed: f32,
    pub air_temp: f32,
    /// Surface heat loss, W/m^2 K. 0 seals the tank.
    pub air_loss: f32,
    pub steam: bool,
    /// Rough size of an ice grain, metres.
    pub grain: f32,
    /// Stress that parts ice grains, over water density, (m/s)^2.
    pub toughness: f32,
    /// Earlier blocks win where they overlap.
    pub blocks: Vec<Block>,
    pub solids: Vec<Solid>,
    /// Whatever else there is, on top of the blocks.
    pub voxels: Option<Voxels>,
    /// Things that keep pouring, and places where everything runs out.
    pub taps: Vec<Tap>,
    pub drains: Vec<Drain>,
    /// Room for this many particles, so things can be added later.
    pub capacity: u32,
}

/// Everything a scene turns into.
#[derive(Default)]
pub(crate) struct Stuff {
    pub particles: Vec<Particle>,
    pub grains: Vec<Grain>,
    pub bonds: Vec<Bond>,
    pub facets: Vec<Facet>,
    /// How many bonds and facets are on the GPU already.
    pub bond_base: usize,
    pub facet_base: usize,
}

impl Scene {
    pub fn new(cells: [u32; 3], h: f32) -> Self {
        Self {
            cells,
            h,
            gravity: 9.81,
            heat_speed: 1.0,
            air_temp: 20.0,
            air_loss: 0.0,
            steam: false,
            grain: 0.17,
            toughness: 9.0,
            blocks: Vec::new(),
            solids: Vec::new(),
            voxels: None,
            taps: Vec::new(),
            drains: Vec::new(),
            capacity: 0,
        }
    }

    /// Size of the tank in metres.
    pub fn size(&self) -> [f32; 3] {
        self.cells.map(|c| c as f32 * self.h)
    }

    /// Does a ray pass through the tank, up to `top` metres?
    pub fn hit_by(&self, ro: [f32; 3], rd: [f32; 3], top: f32) -> bool {
        let size = self.size();
        let (mut near, mut far) = (0.0_f32, f32::MAX);
        for k in 0..3 {
            let end = if k == 1 { size[1].min(top) } else { size[k] };
            let a = -ro[k] / rd[k];
            let b = (end - ro[k]) / rd[k];
            near = near.max(a.min(b));
            far = far.min(a.max(b));
        }
        near < far
    }

    /// Fills every block with eight particles per cell.
    pub(crate) fn build(&self) -> Stuff {
        // Grain 0 means "no grain".
        let mut out = Stuff { grains: vec![Grain::zeroed()], ..Default::default() };
        for (i, b) in self.blocks.iter().enumerate() {
            fill(self, b, &self.blocks[..i], &self.solids, &mut out, None);
        }
        if let Some(v) = &self.voxels {
            let all = |kind| Block { kind, min: [0.0; 3], max: self.size(), temp: 20.0 };
            for kind in (0..8).map(Kind::from).filter(|&k| v.holds(k)) {
                fill(self, &all(kind), &self.blocks, &self.solids, &mut out, Some(v));
            }
        }
        out
    }

    /// Is there any of this in it?
    pub fn holds(&self, kinds: &[Kind]) -> bool {
        self.blocks.iter().any(|b| kinds.contains(&b.kind))
            || self.taps.iter().any(|t| kinds.contains(&t.kind))
            || self.voxels.as_ref().is_some_and(|v| kinds.iter().any(|&k| v.holds(k)))
    }

    pub(crate) fn heat_of(kind: Kind, temp: f32) -> f32 {
        match kind {
            Kind::Water => temp + FUSION,
            Kind::Ice => temp.min(0.0) * 0.5,
            Kind::Sand => temp * 0.2,
            Kind::Jelly => temp * 0.9,
            Kind::Oil => temp * 0.48,
            Kind::Honey => temp * 0.57,
            Kind::Lava => ROCK_LIQUID + (temp - ROCK_MELTS).max(0.0) * ROCK_CAP,
            Kind::Rock => temp.min(ROCK_MELTS) * ROCK_CAP,
            Kind::Steam | Kind::Gone => BOIL_END,
        }
    }
}

/// Small deterministic generator, so a scene is the same every time.
pub(crate) fn noise(i: u32) -> f32 {
    let mut x = i.wrapping_mul(0x9E37_79B9) ^ 0x5BD1_E995;
    x ^= x >> 15;
    x = x.wrapping_mul(0x85EB_CA6B);
    x ^= x >> 13;
    x = x.wrapping_mul(0xC2B2_AE35);
    x ^= x >> 16;
    x as f32 / u32::MAX as f32
}

/// Fills a block with particles. With a map, only where the map has the same
/// stuff, and as warm as the map says.
pub(crate) fn fill(
    scene: &Scene,
    b: &Block,
    taken: &[Block],
    solids: &[Solid],
    out: &mut Stuff,
    map: Option<&Voxels>,
) {
    let gap = scene.h * 0.5;
    let mat = Material::table()[(b.kind as usize).min(7)];
    let tank = scene.size();
    let size: [f32; 3] = std::array::from_fn(|k| b.max[k] - b.min[k]);
    let n: [usize; 3] = size.map(|s| (s / gap).round().max(0.0) as usize);
    let temp_at = |p: [f32; 3]| match map {
        None => Some(b.temp),
        Some(m) => m.at(p, tank, gap).filter(|x| x.0 == b.kind).map(|x| x.1),
    };
    let place = |i: usize| {
        let c = [i % n[0], i / n[0] % n[1], i / (n[0] * n[1])];
        c.map(|i| (i as f32 + 0.5) * gap)
    };

    // Ice is grown from grains, like real ice, so that it cracks along the
    // faces between them.
    let first = out.grains.len();
    let mut seeds: Vec<[f32; 3]> = Vec::new();
    let hard = matches!(b.kind, Kind::Ice | Kind::Rock);
    if hard && first < GRAIN_LIMIT {
        let side = scene.grain.max(2.2 * scene.h) * if b.kind == Kind::Rock { 1.5 } else { 1.0 };
        // With a map, the seeds fall only where there is something.
        let spots: Vec<u32> = match map {
            None => Vec::new(),
            Some(_) => (0..n[0] * n[1] * n[2])
                .filter(|&i| temp_at(std::array::from_fn(|k| b.min[k] + place(i)[k])).is_some())
                .map(|i| i as u32)
                .collect(),
        };
        if map.is_some() && spots.is_empty() {
            return;
        }
        let room = if map.is_some() {
            spots.len() as f32 * gap.powi(3)
        } else {
            size[0] * size[1] * size[2]
        };
        let want = (room / side.powi(3)).round() as usize;
        let want = want.clamp(1, GRAIN_LIMIT - first);
        // Each new seed is the best of a few tries, so grains come out even.
        for s in 0..want {
            let tries = (0..12).map(|t| {
                let r = |k| noise((977 + first as u32 + s as u32 * 12 + t) * 3 + k);
                let p = if spots.is_empty() {
                    [r(0) * size[0], r(1) * size[1], r(2) * size[2]]
                } else {
                    place(spots[(r(0) * (spots.len() - 1) as f32) as usize] as usize)
                };
                let near = seeds.iter().map(|q| gap2(p, *q)).fold(f32::MAX, f32::min);
                (near, p)
            });
            let seed = tries.max_by(|a, b| a.0.total_cmp(&b.0)).unwrap().1;
            seeds.push(seed);
            let mut g = Grain::zeroed();
            g.pos = std::array::from_fn(|k| b.min[k] + seed[k]);
            g.dq = [0.0, 0.0, 0.0, 1.0];
            g.rot = g.dq;
            g.anchor = g.pos;
            g.rock = (b.kind == Kind::Rock) as u32 as f32;
            g.rested = 9.0;
            out.grains.push(g);
        }
    }
    // No numbers left for new pieces: put it in as liquid about to set. It
    // finds itself a piece on the next frame.
    let late = hard && seeds.is_empty();
    let kind = match b.kind {
        Kind::Ice if late => Kind::Water,
        Kind::Rock if late => Kind::Lava,
        k => k,
    };

    let mut mass = 0;
    let mut who = vec![0u32; if seeds.is_empty() { 0 } else { n[0] * n[1] * n[2] }];
    for iz in 0..n[2] {
        for iy in 0..n[1] {
            for ix in 0..n[0] {
                let l = [ix, iy, iz].map(|i| (i as f32 + 0.5) * gap);
                let p: [f32; 3] = std::array::from_fn(|k| b.min[k] + l[k]);
                if taken.iter().any(|t| (0..3).all(|k| p[k] > t.min[k] && p[k] < t.max[k])) {
                    continue;
                }
                let Some(temp) = temp_at(p) else { continue };
                if solids.iter().any(|s| s.distance(p, scene.h) < 0.0) {
                    continue;
                }
                mass = f32_to_half(mat.rho / 8.0 / (1.0 + mat.expand * temp)) as u32;
                let id = out.particles.len() as u32;
                let mut tag = kind as u32 | ((noise(id) * 255.0) as u32) << 24;
                if !seeds.is_empty() {
                    let (mut d0, mut d1, mut near) = (f32::MAX, f32::MAX, 0);
                    for (i, s) in seeds.iter().enumerate() {
                        let d = gap2(l, *s);
                        if d < d0 {
                            (d1, d0, near) = (d0, d, i);
                        } else if d < d1 {
                            d1 = d;
                        }
                    }
                    let g = (first + near) as u32;
                    who[ix + n[0] * (iy + n[1] * iz)] = g;
                    tag |= g << 8;
                    if d1.sqrt() - d0.sqrt() < 1.2 * gap {
                        tag |= 16;
                    }
                }
                let heat = Scene::heat_of(b.kind, temp);
                out.particles.push(Particle {
                    x: p,
                    tag,
                    v: [0.0; 3],
                    h: if late {
                        heat.min(if b.kind == Kind::Ice { -1.0 } else { ROCK_SOFT - 4.0 })
                    } else {
                        heat
                    },
                    c: [0; 4],
                    d: [mass << 16, 0, 0, 0],
                });
            }
        }
    }

    // Two grains are joined by as many particle faces as they share.
    let mut faces: BTreeMap<(u32, u32), f32> = BTreeMap::new();
    let step = [1, n[0], n[0] * n[1]];
    for (i, &a) in who.iter().enumerate() {
        let c = [i % n[0], i / n[0] % n[1], i / step[2]];
        for k in 0..3 {
            if c[k] + 1 < n[k] {
                let other = who[i + step[k]];
                if a != 0 && other != 0 && a != other {
                    *faces.entry((a.min(other), a.max(other))).or_default() += 0.25;
                }
            }
        }
    }
    let mut sides: BTreeMap<u32, Vec<Facet>> = BTreeMap::new();
    for ((a, other), area) in faces {
        if out.bonds.len() + out.bond_base >= MAX_BONDS {
            break;
        }
        let bond = (out.bonds.len() + out.bond_base) as u32;
        // A mere corner in common holds nothing.
        let tough = if b.kind == Kind::Rock { 6.0 } else { 1.0 };
        let strength = if area > 0.5 { tough * (0.6 + 0.8 * noise(a * 517 + other)) } else { 0.0 };
        out.bonds.push(Bond { a, b: other, area, strength });
        let (p, q) = (seeds[a as usize - first], seeds[other as usize - first]);
        let l = gap2(p, q).sqrt();
        for (from, to, id) in [(p, q, a), (q, p, other)] {
            let n = std::array::from_fn(|k| (to[k] - from[k]) / l);
            sides.entry(id).or_default().push(Facet { n, d: l * 0.5, bond, pad: [0; 3] });
        }
    }
    for (i, s) in seeds.iter().enumerate() {
        let id = first + i;
        let mut mine = sides.remove(&(id as u32)).unwrap_or_default();
        for k in if map.is_some() { 0..0 } else { 0..3 } {
            for (sign, d) in [(-1.0, s[k]), (1.0, size[k] - s[k])] {
                let mut n = [0.0; 3];
                n[k] = sign;
                mine.push(Facet { n, d, bond: u32::MAX, pad: [0; 3] });
            }
        }
        out.grains[id].first = (out.facets.len() + out.facet_base) as u32;
        out.grains[id].faces = mine.len() as u32;
        out.grains[id].born =
            who.iter().filter(|&&w| w == id as u32).count() as f32 * half_to_f32(mass as u16);
        out.facets.extend(mine);
    }
}

fn gap2(a: [f32; 3], b: [f32; 3]) -> f32 {
    (0..3).map(|k| (a[k] - b[k]).powi(2)).sum()
}
