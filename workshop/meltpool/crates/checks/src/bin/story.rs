//! What happens in a scene, in numbers.
//!
//!     story scene h seconds every
use meltpool::*;
use meltpool_checks::rig::Rig;

fn main() {
    let a: Vec<String> = std::env::args().skip(1).collect();
    let h: f32 = a[1].parse().unwrap();
    let (long, every): (f32, f32) = (a[2].parse().unwrap(), a[3].parse().unwrap());
    let mut scene = match a[0].as_str() {
        // Rock over a pool, cold or hot.
        "rocks" | "hotrocks" => {
            let mut s = Scene::new([2.0, 1.6, 1.6].map(|x: f32| (x / h).round() as u32), h);
            let [w, _, d] = s.size();
            let put = |kind, min, max, temp| Block { kind, min, max, temp };
            s.blocks.push(put(Kind::Water, [0.0; 3], [w, 0.6, d], 20.0));
            let hot = if a[0] == "rocks" { 20.0 } else { 900.0 };
            s.blocks.push(put(Kind::Rock, [0.6, 0.8, 0.5], [1.4, 1.2, 1.1], hot));
            if hot > 100.0 {
                (s.heat_speed, s.air_loss, s.steam) = (60.0, 15.0, true);
            }
            s
        }
        name => scenes::by_name(name, h).unwrap(),
    };
    if std::env::var("NOSTEAM").is_ok() {
        scene.steam = false;
    }
    if let Ok(x) = std::env::var("HEAT") {
        scene.heat_speed = x.parse().unwrap();
    }
    scene.capacity = 400_000;
    let mut rig = Rig::new(&scene);
    let names = ["water", "ice", "sand", "jelly", "oil", "honey", "lava", "rock", "steam", "gone"];
    let steps = (every * 60.0).round() as u32;
    for k in 0..=(long / every).round() as u32 {
        let (p, b) = rig.read();
        println!("-- {:.2} s, {} particles", k as f32 * every, p.len());
        for (kind, name) in names.iter().enumerate() {
            let mine: Vec<&Particle> = p.iter().filter(|p| p.kind() == kind as u32).collect();
            if mine.is_empty() {
                continue;
            }
            let n = mine.len() as f32;
            let mean = |f: &dyn Fn(&Particle) -> f32| mine.iter().map(|p| f(p)).sum::<f32>() / n;
            let mut v: Vec<f32> =
                mine.iter().map(|p| p.v.iter().map(|v| v * v).sum::<f32>().sqrt()).collect();
            v.sort_by(f32::total_cmp);
            let mut y: Vec<f32> = mine.iter().map(|p| p.x[1]).collect();
            y.sort_by(f32::total_cmp);
            let mut grains: Vec<u32> = mine.iter().map(|p| p.grain()).collect();
            grains.sort();
            grains.dedup();
            println!(
                "   {name:6} n {:7} mass {:9.1}  y {:.3} (99% {:.3})  v {:.2} (99% {:.2})  heat {:.1}  x {:.2} z {:.2}  grains {}",
                mine.len(),
                mine.iter().map(|p| p.mass()).sum::<f32>(),
                mean(&|p| p.x[1]),
                y[(y.len() - 1) * 99 / 100],
                mean(&|p| p.v.iter().map(|v| v * v).sum::<f32>().sqrt()),
                v[(v.len() - 1) * 99 / 100],
                mean(&|p| p.h),
                mean(&|p| p.x[0]),
                mean(&|p| p.x[2]),
                grains.len(),
            );
        }
        // How full cells are, by kind of thing.
        let n = rig.sim.params.n;
        let mut fill = vec![[0.0_f32; 2]; (n[0] * n[1] * n[2]) as usize];
        let table = Material::table();
        for q in p.iter().filter(|q| q.kind() < 8) {
            let g = q.x.map(|x| x / h - 0.5);
            let lo = g.map(f32::floor);
            for k in 0..8 {
                let (mut w, mut i, mut step) = (1.0, 0, 1);
                for a in 0..3 {
                    let up = (k >> a) & 1;
                    let f = g[a] - lo[a];
                    w *= if up == 1 { f } else { 1.0 - f };
                    i += (lo[a] as i32 + up).clamp(0, n[a] as i32 - 1) * step;
                    step *= n[a] as i32;
                }
                let hard = q.kind() == 1 || q.kind() == 7;
                fill[i as usize][hard as usize] += w * q.mass() / table[q.kind() as usize].rho;
            }
        }
        let over = |f: &dyn Fn(&[f32; 2]) -> f32| {
            let mut v: Vec<f32> = fill.iter().map(f).filter(|&x| x > 0.3).collect();
            v.sort_by(f32::total_cmp);
            if v.is_empty() {
                [0.0; 3]
            } else {
                [v[v.len() / 2], v[v.len() * 9 / 10], v[v.len() - 1]]
            }
        };
        println!("   fill: all {:.2?}, rigid {:.2?}", over(&|f| f[0] + f[1]), over(&|f| f[1]));
        for (i, b) in b.iter().enumerate().filter(|(_, b)| b.shape != 0) {
            println!(
                "   body {i}: at {:.3?} v {:.2?} spin {:.2?} T {:.1} fuel {:.3} burn {:.2}",
                b.pos, b.vel, b.spin, b.temp, b.fuel, b.burn
            );
        }
        if std::env::var("MAP").is_ok() {
            // Side view: how many particles in each 10 cm square.
            let size = rig.sim.scene().size();
            for y in (0..(size[1] * 10.0) as usize).rev() {
                let row: String = (0..(size[0] * 10.0) as usize)
                    .map(|x| {
                        let n = p
                            .iter()
                            .filter(|q| {
                                q.kind() < 9
                                    && (q.x[0] * 10.0) as usize == x
                                    && (q.x[1] * 10.0) as usize == y
                            })
                            .count();
                        match n {
                            0 => " .".into(),
                            1..=99 => format!("{n:2}"),
                            _ => "##".into(),
                        }
                    })
                    .collect();
                println!("   {row}");
            }
        }
        if std::env::var("GRAINS").is_ok() {
            let g = rig.grains();
            let mut far = vec![(0u32, 0.0_f32, 9.0_f32, 0.0_f32); g.len()];
            for q in p.iter().filter(|q| q.kind() == 1 || q.kind() == 7) {
                let (i, c) = (q.grain() as usize, g[q.grain() as usize].pos);
                let d = (0..3).map(|k| (q.x[k] - c[k]).powi(2)).sum::<f32>().sqrt();
                let f = &mut far[i];
                *f = (f.0 + 1, f.1.max(d), f.2.min(q.x[1]), f.3.max(q.x[1]));
            }
            for (i, f) in far.iter().enumerate().filter(|(_, f)| f.0 > 0) {
                let g = &g[i];
                println!("   grain {i}: n {} far {:.2} y {:.3}..{:.3} size {:.2} mass {:.1} at {:.2?} v {:.2?} spin {:.2?} rested {:.1} cmass {:.1} kick {:.2?}", f.0, f.1, f.2, f.3, g.size, g.mass, g.pos, g.vel, g.spin, g.rested, g.cmass, g.kick);
            }
        }
        // The air: how hot, how fast, and how high the flames go.
        let m = n.map(|x| x + 2);
        let slots = (m[0] * m[1] * m[2]) as usize;
        let g: Vec<[f32; 4]> = bytemuck::pod_collect_to_vec(
            &rig.fetch(rig.sim.debug_buffers().0, slots as u64 * 11 * 16),
        );
        let (mut hot, mut fast, mut high, mut power) = (0.0_f32, 0.0_f32, 0.0_f32, 0.0_f32);
        for i in 0..slots {
            let (w, a) = (g[6 * slots + i], g[7 * slots + i]);
            hot = hot.max(a[2]);
            fast = fast.max(w[1].abs());
            power += w[3];
            if w[3] > 0.06 {
                high = high.max(((i as u32 / m[0]) % m[1]) as f32 * h);
            }
        }
        // Vapour burns with a time constant of 0.16 s.
        let watts = power * 100.0 * 1206.0 * h * h * h / 0.16;
        println!(
            "   air: {:.0} C hottest, {fast:.1} m/s up, flames to {high:.2} m, {:.0} kW",
            hot * 100.0 + 20.0,
            watts / 1000.0
        );
        for _ in 0..steps {
            rig.frame();
        }
    }
}
