//! What fills a tank, as a map of small cubes. It says nothing about grid size
//! or particles, so a scene saved on one machine opens at any size on another.

use crate::scene::{noise, Scene};
use crate::types::*;

#[derive(Clone, Debug, Default)]
pub struct Voxels {
    pub n: [u32; 3],
    /// Per cube, x first, then y, then z: what it is, plus 16 times how full
    /// it is in fifteenths. 0 is empty.
    pub what: Vec<u8>,
    /// Per cube: how warm, see `warmth`.
    pub warm: Vec<u8>,
}

/// A temperature in one byte: fine where water and ice live, coarse for lava.
pub fn warmth(t: f32) -> u8 {
    (((t + 50.0) / 1400.0).clamp(0.0, 1.0).sqrt() * 255.0).round() as u8
}
pub fn degrees(w: u8) -> f32 {
    (w as f32 / 255.0).powi(2) * 1400.0 - 50.0
}

impl Voxels {
    /// Sorts particles into cubes about `step` metres wide.
    pub fn of(particles: &[Particle], size: [f32; 3], h: f32, step: f32) -> Self {
        let n = size.map(|x| (x / step).round().clamp(1.0, 255.0) as u32);
        let cube: [f32; 3] = std::array::from_fn(|k| size[k] / n[k] as f32);
        let total = (n[0] * n[1] * n[2]) as usize;
        // Volume and heat by kind; at most two kinds share a cube often enough
        // to matter, so the most common one wins.
        let mut sums = vec![[0.0_f32; 16]; total];
        let table = Material::table();
        for p in particles.iter().filter(|p| p.kind() < Kind::Gone as u32) {
            // Steam goes back to being the water it was.
            let kind = if p.is(Kind::Steam) { 0 } else { p.kind() as usize };
            let c: [u32; 3] =
                std::array::from_fn(|k| ((p.x[k] / cube[k]).max(0.0) as u32).min(n[k] - 1));
            let i = (c[0] + n[0] * (c[1] + n[1] * c[2])) as usize;
            let t = temp_of(p.kind(), p.h).min(if kind == 0 { 100.0 } else { 1300.0 });
            // The room it takes up as warm as it is: filling a tank from the
            // map makes warm things lighter again.
            let v = p.mass() / table[kind].rho * (1.0 + table[kind].expand * t);
            sums[i][kind] += v;
            sums[i][8 + kind] += v * t;
        }
        let full = cube.iter().product::<f32>() / (h * h * h);
        let (mut what, mut warm) = (vec![0; total], vec![0; total]);
        // What each kind is still owed from cubes that went to another.
        let mut owed = [0.0_f32; 8];
        for (i, s) in sums.iter().enumerate() {
            let all: f32 = s[..8].iter().sum();
            let part = (all / full * 15.0).round().min(15.0) as u8;
            if part == 0 {
                continue;
            }
            // The most common kind has it, unless it is a close call: then the
            // one that has lost out most so far, so that totals come out right.
            let best = (0..8).max_by(|&a, &b| s[a].total_cmp(&s[b])).unwrap();
            let k = (0..8)
                .filter(|&a| s[a] > 0.55 * s[best])
                .max_by(|&a, &b| (s[a] + owed[a]).total_cmp(&(s[b] + owed[b])))
                .unwrap();
            for a in 0..8 {
                owed[a] += s[a] - if a == k { all } else { 0.0 };
            }
            what[i] = k as u8 | part << 4;
            warm[i] = warmth(s[8 + k] / s[k]);
        }
        Self { n, what, warm }
    }

    /// What is at this point of a tank of this size, if anything. `gap` is how
    /// far apart such points are.
    pub(crate) fn at(&self, p: [f32; 3], size: [f32; 3], gap: f32) -> Option<(Kind, f32)> {
        let u: [f32; 3] = std::array::from_fn(|k| p[k] / size[k] * self.n[k] as f32);
        let c: [u32; 3] = std::array::from_fn(|k| (u[k].max(0.0) as u32).min(self.n[k] - 1));
        let i = (c[0] + self.n[0] * (c[1] + self.n[1] * c[2])) as usize;
        let what = *self.what.get(i)?;
        if what == 0 {
            return None;
        }
        // A cube that is not full holds its share at the bottom. Points on the
        // edge of that take their chance, so that on average it comes out even.
        let part = (what >> 4) as f32 / 15.0;
        let up = u[1] - c[1] as f32;
        let step = gap / size[1] * self.n[1] as f32;
        let dice = noise(
            p.iter().fold(7, |n: u32, x| n.wrapping_mul(16777619) ^ (x / gap).round() as u32),
        );
        (part > 0.97 || up + (dice - 0.5) * step < part)
            .then(|| (Kind::from(what as u32 & 15), degrees(self.warm[i])))
    }

    pub fn holds(&self, kind: Kind) -> bool {
        self.what.iter().any(|&w| w != 0 && w as u32 & 15 == kind as u32)
    }

    /// Share of the tank that is taken.
    pub fn filled(&self) -> f32 {
        self.what.iter().map(|&w| (w >> 4) as f32 / 15.0).sum::<f32>()
            / self.what.len().max(1) as f32
    }
}

/// Heat content to degrees, as in common.wgsl.
pub fn temp_of(kind: u32, h: f32) -> f32 {
    match kind {
        6 | 7 if h < ROCK_SOFT => h / ROCK_CAP,
        6 | 7 => ROCK_MELTS + (h - ROCK_LIQUID).max(0.0) / ROCK_CAP,
        2..=5 => h / Material::table()[kind as usize].heat_cap,
        _ if h < 0.0 => h / 0.5,
        _ if h < FUSION => 0.0,
        _ if h < BOIL_START => h - FUSION,
        _ => 100.0,
    }
}

impl Scene {
    /// A scene as it stands now, ready to be built again at any grid size.
    pub fn with(&self, voxels: Voxels) -> Scene {
        Scene { blocks: Vec::new(), voxels: Some(voxels), ..self.clone() }
    }
}
