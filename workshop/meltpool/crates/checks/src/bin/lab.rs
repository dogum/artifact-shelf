//! A bench for looking inside: how well the pressure solve converges, where
//! things are, and how long a frame takes.
use meltpool::*;
use meltpool_checks::rig::Rig;

fn main() {
    let a: Vec<String> = std::env::args().skip(1).collect();
    let name = a.first().map(String::as_str).unwrap_or("quench");
    let h: f32 = a.get(1).and_then(|x| x.parse().ok()).unwrap_or(0.1);
    let frames: u32 = a.get(2).and_then(|x| x.parse().ok()).unwrap_or(120);
    let every: u32 = a.get(3).and_then(|x| x.parse().ok()).unwrap_or(20);
    let s = match name {
        "pool" => {
            let c: Vec<u32> = std::env::var("CELLS")
                .unwrap_or("20,14,20".into())
                .split(',')
                .map(|x| x.parse().unwrap())
                .collect();
            let mut s = Scene::new([c[0], c[1], c[2]], h);
            let [w, _, d] = s.size();
            s.blocks.push(Block {
                kind: Kind::Water,
                min: [0.0; 3],
                max: [w, 10.0 * h, d],
                temp: 20.0,
            });
            s
        }
        "crate" => {
            let mut s = Scene::new([20, 22, 20], h);
            let [w, _, d] = s.size();
            s.blocks.push(Block { kind: Kind::Water, min: [0.0; 3], max: [w, 0.5, d], temp: 20.0 });
            s.solids.push(Solid::crate_box([0.2, 0.15, 0.2], [0.5, 0.7, 0.5], 0.5));
            s
        }
        _ => scenes::by_name(name, h).unwrap(),
    };
    let mut rig = Rig::new(&s);
    println!(
        "{} particles, cells {:?}, {} steps a frame, {} grains, {} bonds",
        rig.sim.count(),
        s.cells,
        rig.sim.substeps_for(1.0 / 60.0),
        rig.sim.params.grain_count,
        rig.sim.params.bond_count
    );
    report(&rig, 0);
    for f in 1..=frames {
        rig.frame();
        if f % every == 0 {
            report(&rig, f);
        }
    }
}

fn report(rig: &Rig, f: u32) {
    let (p, b) = rig.read();
    let mut line = format!("{:5.2}s ", f as f32 / 60.0);
    for (k, n) in [(0, "water"), (1, "ice"), (2, "sand"), (3, "jelly"), (4, "steam")] {
        let v: Vec<_> = p.iter().filter(|q| q.kind() == k).collect();
        if v.is_empty() {
            continue;
        }
        let y = v.iter().map(|q| q.x[1] as f64).sum::<f64>() / v.len() as f64;
        let top = v.iter().map(|q| q.x[1]).fold(0.0, f32::max);
        let sp = (v.iter().map(|q| q.v.iter().map(|x| (x * x) as f64).sum::<f64>()).sum::<f64>()
            / v.len() as f64)
            .sqrt();
        line += &format!(" {n} n {} y {y:.4} top {top:.3} v {sp:.3}", v.len());
    }
    if p.iter().any(|q| !q.x.iter().chain(&q.v).all(|x| x.is_finite())) {
        line += " NAN";
    }
    for q in b.iter().filter(|q| q.shape != 0).take(3) {
        line += &format!(" | body y {:.3} v {:.2} T {:.0}", q.pos[1], q.vel[1], q.temp);
    }
    if rig.sim.params.grain_count > 1 {
        let whole = rig.bonds().iter().filter(|b| b.strength > 0.0).count();
        line += &format!(" | bonds {whole}");
    }
    line += &format!(" | {}", residual(rig));
    println!("{line}");
}

fn residual(rig: &Rig) -> String {
    let n = rig.sim.params.n.map(|x| x as usize);
    let m = n.map(|x| x + 2);
    let slots = (m[0] * m[1] * m[2]) as u64;
    let (_, [l, r, x]) = rig.sim.debug_buffers();
    let l: Vec<[f32; 4]> = bytemuck::pod_collect_to_vec(&rig.fetch(l, slots * 16));
    let r: Vec<f32> = bytemuck::pod_collect_to_vec(&rig.fetch(r, slots * 4));
    let x: Vec<f32> = bytemuck::pod_collect_to_vec(&rig.fetch(x, slots * 4));
    let at = |i: usize, j: usize, k: usize| i + m[0] * (j + m[1] * k);
    let (mut sum, mut worst, mut cells, mut start) = (0.0f64, 0.0f64, 0, 0.0f64);
    for k in 1..=n[2] {
        for j in 1..=n[1] {
            for i in 1..=n[0] {
                let c = at(i, j, k);
                if l[c][3] <= 0.0 {
                    continue;
                }
                let near = l[c][0] * x[c - 1]
                    + l[c][1] * x[c - m[0]]
                    + l[c][2] * x[c - m[0] * m[1]]
                    + l[c + 1][0] * x[c + 1]
                    + l[c + m[0]][1] * x[c + m[0]]
                    + l[c + m[0] * m[1]][2] * x[c + m[0] * m[1]];
                let e = (r[c] + near - l[c][3] * x[c]) as f64;
                cells += 1;
                start += (r[c] as f64).powi(2);
                if x[c] <= 0.0 && e < 0.0 {
                    continue;
                }
                sum += e * e;
                worst = worst.max(e.abs());
            }
        }
    }
    let rms = |s: f64| (s / cells.max(1) as f64).sqrt();
    format!(
        "residual {:.1e} of {:.1e} m/s, worst {:.1e}, {cells} cells",
        rms(sum),
        rms(start),
        worst
    )
}
