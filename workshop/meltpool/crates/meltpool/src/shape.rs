//! Shapes of rigid bodies. The distances mirror `shape_far` in common.wgsl.

use std::f32::consts::PI;

/// Everything round has y for its axis.
#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Shape {
    Sphere {
        r: f32,
    },
    Box {
        half: [f32; 3],
    },
    /// Lies flat: `r` to the middle of the tube, `tube` its radius.
    Ring {
        r: f32,
        tube: f32,
    },
    Cylinder {
        r: f32,
        half: f32,
    },
    /// A water wheel with eight buckets, `half` as wide as it is.
    Wheel {
        r: f32,
        half: f32,
    },
    /// Three blades, `chord` half as wide as one of them.
    Propeller {
        r: f32,
        chord: f32,
    },
    /// A box without a lid.
    Basin {
        half: [f32; 3],
    },
    Pipe {
        r: f32,
        half: f32,
    },
    Fan {
        r: f32,
        half: f32,
    },
}

/// Half the thickness of blades, buckets and pipes.
const THIN: f32 = 0.018;
const BASIN: f32 = 0.022;

fn slab(a: [f32; 3]) -> f32 {
    let out = a.iter().map(|x| x.max(0.0).powi(2)).sum::<f32>().sqrt();
    out + a[0].max(a[1]).max(a[2]).min(0.0)
}

fn slab2(a: f32, b: f32) -> f32 {
    a.max(0.0).hypot(b.max(0.0)) + a.max(b).min(0.0)
}

fn sector(x: f32, y: f32, n: f32) -> (f32, f32) {
    let w = 2.0 * PI / n;
    let a = y.atan2(x);
    let (s, c) = (a - w * (a / w).round()).sin_cos();
    (x.hypot(y) * c, x.hypot(y) * s)
}

impl Shape {
    /// Number and measures, as the shaders want them.
    pub(crate) fn code(&self) -> (u32, [f32; 3]) {
        match *self {
            Shape::Sphere { r } => (1, [r; 3]),
            Shape::Box { half } => (2, half),
            Shape::Ring { r, tube } => (3, [r, tube, 0.0]),
            Shape::Cylinder { r, half } => (4, [r, half, 0.0]),
            Shape::Wheel { r, half } => (5, [r, half, THIN]),
            Shape::Propeller { r, chord } => (6, [r, chord, THIN]),
            Shape::Basin { half } => (7, half),
            Shape::Pipe { r, half } => (8, [r, half, THIN]),
            Shape::Fan { r, half } => (9, [r, half, THIN]),
        }
    }

    pub(crate) fn from_code(code: u32, [a, b, c]: [f32; 3]) -> Self {
        match code {
            1 => Shape::Sphere { r: a },
            3 => Shape::Ring { r: a, tube: b },
            4 => Shape::Cylinder { r: a, half: b },
            5 => Shape::Wheel { r: a, half: b },
            6 => Shape::Propeller { r: a, chord: b },
            7 => Shape::Basin { half: [a, b, c] },
            8 => Shape::Pipe { r: a, half: b },
            9 => Shape::Fan { r: a, half: b },
            _ => Shape::Box { half: [a, b, c] },
        }
    }

    /// Half the size of the box around it.
    pub fn half_box(&self, h: f32) -> [f32; 3] {
        match *self {
            Shape::Sphere { r } => [r; 3],
            Shape::Box { half } | Shape::Basin { half } => half,
            Shape::Ring { r, tube } => [r + tube, tube, r + tube],
            Shape::Wheel { r, half } => [r, half + THIN.max(0.35 * h), r],
            Shape::Propeller { r, chord } => [r, (1.1 * chord).max(0.38 * r), r],
            Shape::Cylinder { r, half } | Shape::Pipe { r, half } | Shape::Fan { r, half } => {
                [r, half, r]
            }
        }
    }

    /// Distance to the surface, negative inside. `h` is the cell size: nothing
    /// is made thinner than the grid can feel.
    pub fn distance(&self, q: [f32; 3], h: f32) -> f32 {
        let [x, y, z] = q;
        let r = x.hypot(z);
        let thin = THIN.max(0.35 * h);
        match *self {
            Shape::Sphere { r } => (x * x + y * y + z * z).sqrt() - r,
            Shape::Box { half } => slab([x.abs() - half[0], y.abs() - half[1], z.abs() - half[2]]),
            Shape::Ring { r: big, tube } => (r - big).hypot(y) - tube,
            Shape::Cylinder { r: big, half } => slab2(r - big, y.abs() - half),
            Shape::Wheel { r: big, half } => {
                let (u, v) = sector(x, z, 8.0);
                let y = y.abs();
                let paddle = slab([(u - 0.8 * big).abs() - 0.2 * big, y - half, v.abs() - thin]);
                let floor = slab2((r - 0.61 * big).abs() - thin, y - half);
                let rim = slab2((r - 0.8 * big).abs() - 0.2 * big, (y - half).abs() - thin);
                let spoke =
                    slab([(u - 0.33 * big).abs() - 0.33 * big, y - 1.5 * thin, v.abs() - thin]);
                let hub = slab2(r - 0.12 * big, y - half);
                paddle.min(floor).min(rim).min(spoke).min(hub)
            }
            Shape::Propeller { r: big, chord } => {
                let (u, v) = sector(x, z, 3.0);
                let k = (u / big).clamp(0.0, 1.0);
                let (s, c) = (1.15 + (0.45 - 1.15) * k).sin_cos();
                let along = c * v + s * y;
                let off = c * y - s * v;
                let wide = chord * (0.55 + 0.9 * k * (1.25 - k));
                let blade = 0.85
                    * slab([
                        (u - 0.55 * big).abs() - 0.45 * big,
                        along.abs() - wide,
                        off.abs() - 0.7 * thin,
                    ]);
                let hub = (x * x + 0.2025 * y * y + z * z).sqrt() - 0.17 * big;
                blade.min(hub)
            }
            Shape::Basin { half } => {
                let t = BASIN.max(0.35 * h);
                let inner = slab([
                    x.abs() - half[0] + 2.0 * t,
                    (y - 2.0 * t - half[1]).abs() - 2.0 * half[1],
                    z.abs() - half[2] + 2.0 * t,
                ]);
                slab([x.abs() - half[0], y.abs() - half[1], z.abs() - half[2]]).max(-inner)
            }
            Shape::Pipe { r: big, half } => slab2((r - big + thin).abs() - thin, y.abs() - half),
            Shape::Fan { r: big, half } => {
                let pipe = slab2((r - big + thin).abs() - thin, y.abs() - half);
                pipe.min(slab2(r - 0.16 * big, y.abs() - 0.8 * half))
            }
        }
    }

    /// Volume, and moments of inertia for a mass of one.
    pub fn weigh(&self, h: f32) -> (f32, [f32; 3]) {
        match *self {
            Shape::Sphere { r } => (4.0 / 3.0 * PI * r * r * r, [0.4 * r * r; 3]),
            Shape::Box { half: [a, b, c] } => (
                8.0 * a * b * c,
                [(b * b + c * c) / 3.0, (a * a + c * c) / 3.0, (a * a + b * b) / 3.0],
            ),
            Shape::Ring { r, tube } => {
                let side = 0.5 * r * r + 0.625 * tube * tube;
                (2.0 * PI * PI * r * tube * tube, [side, r * r + 0.75 * tube * tube, side])
            }
            Shape::Cylinder { r, half } => {
                let side = (3.0 * r * r + 4.0 * half * half) / 12.0;
                (2.0 * PI * r * r * half, [side, 0.5 * r * r, side])
            }
            _ => {
                // Everything else by adding up small boxes.
                const N: usize = 56;
                let e = self.half_box(h);
                let step = e.map(|x| 2.0 * x / N as f32);
                let small = step[0].min(step[1]).min(step[2]);
                let (mut v, mut s) = (0.0_f64, [0.0_f64; 3]);
                for i in 0..N * N * N {
                    let c = [i % N, i / N % N, i / N / N];
                    let q: [f32; 3] = std::array::from_fn(|k| (c[k] as f32 + 0.5) * step[k] - e[k]);
                    let w = (0.5 - self.distance(q, h) / small).clamp(0.0, 1.0) as f64;
                    if w > 0.0 {
                        v += w;
                        (0..3).for_each(|k| s[k] += w * (q[k] as f64).powi(2));
                    }
                }
                let v = v.max(1e-9);
                let [x, y, z] = s.map(|s| (s / v) as f32);
                let cell = step[0] * step[1] * step[2];
                (v as f32 * cell, [y + z, x + z, x + y])
            }
        }
    }

    /// Area of its surface, near enough, for how thick the wood behind it is.
    pub(crate) fn skin(&self, h: f32) -> f32 {
        match *self {
            Shape::Sphere { r } => 4.0 * PI * r * r,
            Shape::Box { half: [a, b, c] } => 8.0 * (a * b + b * c + a * c),
            Shape::Ring { r, tube } => 4.0 * PI * PI * r * tube,
            Shape::Cylinder { r, half } => 2.0 * PI * r * (r + 2.0 * half),
            // Plates: both sides of each.
            _ => self.weigh(h).0 / THIN.max(0.35 * h),
        }
    }
}
