//! Plain dots, drawn on the CPU: a quick look at where everything is.
//!
//!     peek scene h out-prefix time time time...
use meltpool::*;
use meltpool_checks::rig::Rig;

fn main() {
    let a: Vec<String> = std::env::args().skip(1).collect();
    let h: f32 = a[1].parse().unwrap();
    let s = scenes::by_name(&a[0], h).unwrap();
    let mut rig = Rig::new(&s);
    if let Ok(g) = std::env::var("GLUE") {
        rig.sim.params.glue = g.parse().unwrap();
    }
    let mut f = 0;
    for (i, t) in a[3..].iter().enumerate() {
        let goal = (t.parse::<f32>().unwrap() * 60.0) as u32;
        while f < goal {
            rig.frame();
            f += 1;
        }
        draw(&rig, &format!("{}{i}.png", a[2]));
    }
}

fn draw(rig: &Rig, path: &str) {
    let (w, hh) = (640usize, 400usize);
    let (p, b) = rig.read();
    let mut root: Vec<usize> = (0..MAX_GRAINS).collect();
    fn find(r: &mut Vec<usize>, mut i: usize) -> usize {
        while r[i] != i {
            r[i] = r[r[i]];
            i = r[i];
        }
        i
    }
    for q in rig.bonds().iter().filter(|q| q.strength > 0.0) {
        let (x, y) = (find(&mut root, q.a as usize), find(&mut root, q.b as usize));
        root[x.max(y)] = x.min(y);
    }
    let cam = scenes::camera(rig.sim.scene());
    let mut img = vec![[18u8, 22, 28]; w * hh];
    let mut deep = vec![f32::MAX; w * hh];
    let (eye, _) = cam.ray(0.0, 0.0, w as f32 / hh as f32);
    let ahead = cam.ray(0.0, cam.lift, 1.0).1;
    let (sy, cy) = cam.yaw.sin_cos();
    let right = [cy, 0.0, -sy];
    let up = [
        ahead[1] * right[2] - ahead[2] * right[1],
        ahead[2] * right[0] - ahead[0] * right[2],
        ahead[0] * right[1] - ahead[1] * right[0],
    ]
    .map(|x| -x);
    let z = (cam.fov * 0.5).tan();
    let dot = |a: [f32; 3], b: [f32; 3]| a[0] * b[0] + a[1] * b[1] + a[2] * b[2];
    let mut dotted = |x: [f32; 3], r: f32, c: [f32; 3]| {
        let d = [x[0] - eye[0], x[1] - eye[1], x[2] - eye[2]];
        let t = dot(d, ahead);
        let px = (dot(d, right) / t / z / (w as f32 / hh as f32) + 1.0) * 0.5 * w as f32;
        let py = (1.0 - dot(d, up) / t / z - cam.lift) * 0.5 * hh as f32;
        let pr = (r / t / z * 0.5 * hh as f32).max(0.7);
        for j in (py - pr) as i32..=(py + pr) as i32 {
            for i in (px - pr) as i32..=(px + pr) as i32 {
                if i < 0 || j < 0 || i >= w as i32 || j >= hh as i32 {
                    continue;
                }
                let (u, v) = ((i as f32 + 0.5 - px) / pr, (j as f32 + 0.5 - py) / pr);
                let q = 1.0 - u * u - v * v;
                if q < 0.0 {
                    continue;
                }
                let depth = t - r * q.sqrt();
                let k = i as usize + w * j as usize;
                if depth < deep[k] {
                    deep[k] = depth;
                    let l = 0.45 + 0.55 * (0.5 * q.sqrt() - 0.6 * v - 0.3 * u).clamp(0.0, 1.0);
                    img[k] = c.map(|c| (c * l * 255.0).clamp(0.0, 255.0) as u8);
                }
            }
        }
    };
    for q in &p {
        let c = match q.kind() {
            0 => {
                let t = ((q.h - FUSION) / 80.0).clamp(0.0, 1.0);
                let v = (q.v.iter().map(|x| x * x).sum::<f32>().sqrt() * 0.3).min(0.6);
                [0.1 + t + v, 0.35 + v, 0.8 - 0.4 * t + v]
            }
            1 => {
                let g = find(&mut root, q.grain() as usize) as u32;
                let n = |k: u32| ((g * 7919 + k * 104729) % 97) as f32 / 97.0;
                let e = if q.tag & 16 != 0 { 0.75 } else { 1.0 };
                [e * (0.7 + 0.3 * n(1)), e * (0.7 + 0.3 * n(2)), e * (0.7 + 0.3 * n(3))]
            }
            2 => [0.85, 0.7, 0.4],
            3 => [0.4, 0.85, 0.35],
            _ => [1.0, 0.4, 0.9],
        };
        dotted(q.x, 0.25 * rig.sim.params.h, c);
    }
    for q in b.iter().filter(|q| q.shape != 0) {
        // felt out with dots on the surface
        for i in 0..3000 {
            let y = 1.0 - 2.0 * (i as f32 + 0.5) / 3000.0;
            let a = i as f32 * 2.39996;
            let r = (1.0 - y * y).sqrt();
            let u = [r * a.cos(), y, r * a.sin()];
            let l = match q.shape {
                1 => u.map(|x| x * q.dims[0]),
                2 => {
                    let m = (u[0].abs()).max(u[1].abs()).max(u[2].abs());
                    [u[0] / m * q.dims[0], u[1] / m * q.dims[1], u[2] / m * q.dims[2]]
                }
                _ => {
                    let t = i as f32 * 0.7548777 * std::f32::consts::TAU;
                    let k = i as f32 * 0.5698403 * std::f32::consts::TAU;
                    [
                        (q.dims[0] + q.dims[1] * k.cos()) * t.cos(),
                        q.dims[1] * k.sin(),
                        (q.dims[0] + q.dims[1] * k.cos()) * t.sin(),
                    ]
                }
            };
            let t = [
                2.0 * (q.rot[1] * l[2] - q.rot[2] * l[1]),
                2.0 * (q.rot[2] * l[0] - q.rot[0] * l[2]),
                2.0 * (q.rot[0] * l[1] - q.rot[1] * l[0]),
            ];
            let v = [
                l[0] + q.rot[3] * t[0] + q.rot[1] * t[2] - q.rot[2] * t[1],
                l[1] + q.rot[3] * t[1] + q.rot[2] * t[0] - q.rot[0] * t[2],
                l[2] + q.rot[3] * t[2] + q.rot[0] * t[1] - q.rot[1] * t[0],
            ];
            let hot = ((q.temp - 400.0) / 600.0).clamp(0.0, 1.0);
            dotted(
                [q.pos[0] + v[0], q.pos[1] + v[1], q.pos[2] + v[2]],
                0.02,
                if hot > 0.0 { [0.5 + hot, 0.35 * hot + 0.1, 0.1] } else { q.color },
            );
        }
    }
    let f = std::fs::File::create(path).unwrap();
    let mut e = png::Encoder::new(f, w as u32, hh as u32);
    e.set_color(png::ColorType::Rgb);
    e.write_header().unwrap().write_image_data(&img.concat()).unwrap();
}
