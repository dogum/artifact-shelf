//! Runs a scene and writes PNG stills: shoot <scene> <dx> <width> <out-prefix> <seconds>...
use meltpool::*;
use meltpool_checks::rig::{snapshot, Rig};

fn main() {
    let a: Vec<String> = std::env::args().skip(1).collect();
    let (name, dx, w, out) =
        (&a[0], a[1].parse::<f32>().unwrap(), a[2].parse::<u32>().unwrap(), &a[3]);
    let times: Vec<f32> = a[4..].iter().map(|t| t.parse().unwrap()).collect();
    let h = std::env::var("TALL").map_or(w * 9 / 16, |t| t.parse().unwrap());
    let env = |k: &str| std::env::var(k).ok().and_then(|v| v.parse::<f32>().ok());
    let mut s = scenes::by_name(name, dx).expect("unknown scene");
    if env("STILL").is_some() {
        s.solids.clear();
        s.blocks.remove(0);
    }
    if env("NOBALL").is_some() {
        s.solids.clear();
    }
    if env("NOSTEAM").is_some() {
        s.steam = false;
    }
    if env("COLD").is_some() {
        s.solids.iter_mut().for_each(|b| b.temp = 20.0);
    }
    if let Some(v) = env("GRAIN") {
        s.grain = v;
    }
    // DROP=sand,jelly lets blocks fall in, as the page's buttons do.
    let drops = std::env::var("DROP").unwrap_or_default();
    if !drops.is_empty() {
        s.capacity = 2_000_000;
    }
    s.capacity = s.capacity.max(1_500_000);
    let mut rig = Rig::new(&s);
    for (i, what) in drops.split(',').filter(|d| !d.is_empty()).enumerate() {
        let kind = if what == "sand" { Kind::Sand } else { Kind::Jelly };
        let [w, h, d] = s.size();
        let (x, y, z) = (w * [0.5, 0.3][i % 2], h - 0.42, d * [0.5, 0.38][i % 2]);
        let r = 0.24;
        let b = Block { kind, min: [x - r, y - r, z - r], max: [x + r, y + r, z + r], temp: 20.0 };
        assert!(rig.sim.add_block(&rig.queue, &b));
    }
    if let Some(v) = env("GLUE") {
        rig.sim.params.glue = v;
    }
    // POUR=kind: a stream of it in the middle.
    if let Some(k) = env("POUR") {
        let kind = Kind::from(k as u32);
        let temp = [20.0, -10.0, 20.0, 20.0, 20.0, 20.0, 1180.0, 20.0][k as usize];
        rig.sim.set_taps(vec![Tap {
            kind,
            temp,
            pos: [1.8, 2.0, 1.0],
            dir: [0.0, -1.0, 0.0],
            radius: 0.1,
            speed: 1.6,
        }]);
    }
    let mut view = View::new(&rig.shop, &rig.sim, wgpu::TextureFormat::Rgba8Unorm);
    if let Some(v) = env("LAMP") {
        view.lamp = v;
    }
    if let Some(v) = env("SCALE") {
        view.scale = v;
    }
    let mut cam = scenes::camera(&s);
    if let Ok(v) = std::env::var("AT") {
        let v: Vec<f32> = v.split(',').map(|x| x.parse().unwrap()).collect();
        cam.target = [v[0], v[1], v[2]];
    }
    if let Some(v) = env("YAW") {
        cam.yaw = v;
    }
    if let Some(v) = env("PITCH") {
        cam.pitch = v;
    }
    if let Some(v) = env("DIST") {
        cam.distance = v;
    }
    let mut f = 0;
    if out == "-" {
        // Raw RGBA frames to stdout at 30 a second, circling slowly.
        use std::io::Write;
        let mut pipe = std::io::stdout().lock();
        for i in 0..(times[0] * 30.0) as u32 {
            cam.yaw = 0.42 + 0.22 * (i as f32 / 30.0 * 0.35).sin();
            pipe.write_all(&snapshot(&rig, &mut view, &cam, w, h)).unwrap();
            rig.frame();
            rig.frame();
        }
        return;
    }
    // FREEZE=6 draws the freezer along the front of the pool for 6 s.
    let freeze = env("FREEZE").unwrap_or(0.0);
    for t in times {
        while (f as f32) < t * 60.0 {
            let k = (f as f32 / 60.0 - 1.0) / freeze.max(1e-3);
            if (0.0..1.0).contains(&k) {
                let ro = cam.ray(0.0, 0.0, 1.0).0;
                let to = [0.7 + 0.7 * k, 0.95, s.size()[2] - 0.05];
                let d = [0, 1, 2].map(|i| to[i] - ro[i]);
                let l = d.iter().map(|v| v * v).sum::<f32>().sqrt();
                rig.sim.press(Tool::Freeze, ro, d.map(|v| v / l), [0.0; 3], f == 60);
            } else {
                rig.sim.release();
            }
            rig.frame();
            f += 1;
        }
        // The picture settles over several frames, as it would on screen.
        for _ in 0..env("WARM").unwrap_or(10.0) as u32 {
            snapshot(&rig, &mut view, &cam, w, h);
            rig.frame();
            f += 1;
        }
        let px = snapshot(&rig, &mut view, &cam, w, h);
        let path = format!("{out}-{t:05.2}.png");
        let file = std::io::BufWriter::new(std::fs::File::create(&path).unwrap());
        let mut e = png::Encoder::new(file, w, h);
        e.set_color(png::ColorType::Rgba);
        e.write_header().unwrap().write_image_data(&px).unwrap();
        println!("{path}");
    }
}
