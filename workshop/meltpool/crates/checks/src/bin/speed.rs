//! Where the time goes: speed [scene] [cell size] [frames] [width]
use meltpool::*;
use meltpool_checks::rig::Rig;

fn main() {
    let a: Vec<String> = std::env::args().skip(1).collect();
    let name = a.first().map(String::as_str).unwrap_or("quench");
    let num = |i: usize, or: f32| a.get(i).and_then(|x| x.parse().ok()).unwrap_or(or);
    let (h, frames, w) = (num(1, 0.1), num(2, 30.0) as u32, num(3, 0.0) as u32);
    let s = scenes::by_name(name, h).unwrap();
    let mut rig = Rig::new(&s);
    let mut watch = Stopwatch::new(&rig.device, &rig.queue).expect("this GPU has no timers");
    let mut view = View::new(&rig.shop, &rig.sim, wgpu::TextureFormat::Rgba8Unorm);
    view.scale = num(4, 1.0);
    let cam = scenes::camera(&s);
    let size = [w.max(16), (w * 9 / 16).max(16)];
    let target = rig.device.create_texture(&wgpu::TextureDescriptor {
        label: None,
        size: wgpu::Extent3d { width: size[0], height: size[1], depth_or_array_layers: 1 },
        mip_level_count: 1,
        sample_count: 1,
        dimension: wgpu::TextureDimension::D2,
        format: wgpu::TextureFormat::Rgba8Unorm,
        usage: wgpu::TextureUsages::RENDER_ATTACHMENT,
        view_formats: &[],
    });
    let to = target.create_view(&Default::default());
    let steps = rig.sim.substeps_for(1.0 / 60.0);
    let mut sum: Vec<(&str, f32)> = Vec::new();
    let mut timed = 0;
    let mut start = std::time::Instant::now();
    for f in 0..frames + 5 {
        if f == 5 {
            start = std::time::Instant::now();
        }
        watch.begin();
        let mut e = rig.device.create_command_encoder(&Default::default());
        rig.sim.advance_timed(&rig.queue, &mut e, 1.0 / 60.0, steps, Some(&mut watch));
        if w > 0 {
            view.draw_timed(
                &rig.shop,
                &rig.queue,
                &mut e,
                &rig.sim,
                &cam,
                &to,
                size,
                Some(&mut watch),
            );
        }
        watch.end(&mut e);
        rig.queue.submit([e.finish()]);
        watch.poll();
        rig.device.poll(wgpu::PollType::wait_indefinitely()).unwrap();
        if let Some(t) = watch.poll().filter(|_| f >= 5) {
            timed += 1;
            for (n, ms) in t {
                match sum.iter_mut().find(|e| e.0 == n) {
                    Some(e) => e.1 += ms,
                    None => sum.push((n, ms)),
                }
            }
        }
    }
    let ms = start.elapsed().as_secs_f32() * 1e3 / frames as f32;
    println!(
        "{name}, {} particles, {:?} cells, {steps} steps a frame: {ms:.1} ms a frame",
        rig.sim.count(),
        s.cells
    );
    for (n, t) in sum {
        println!("  {:>8.2} ms  {n}", t / timed as f32);
    }
}
