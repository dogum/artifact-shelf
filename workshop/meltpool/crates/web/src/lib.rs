//! The browser shell: a canvas, a cursor and a few buttons around the engine.
#![cfg(target_arch = "wasm32")]

use meltpool::{
    mul, scenes, Block, Body, Camera, Drain, Hinge, Hold, Kind, Particle, Pick, Scene, Shape, Shop,
    Sim, Snapshot, Solid, Stopwatch, Tally, Tap, Tool, View, Voxels, MAX_PARTICLES,
};
use std::sync::atomic::{AtomicU32, AtomicU64, Ordering};
use std::sync::{Arc, Mutex};
use wasm_bindgen::prelude::*;

/// Tracks how long the GPU takes, from the moment work can start to the
/// moment it is done.
#[derive(Default)]
struct Pace {
    in_flight: AtomicU32,
    last_done: AtomicU64,
    busy_ms: AtomicU64,
}

fn now() -> f64 {
    web_sys::window().and_then(|w| w.performance()).map_or(0.0, |p| p.now())
}

#[wasm_bindgen]
pub struct App {
    device: wgpu::Device,
    queue: wgpu::Queue,
    surface: wgpu::Surface<'static>,
    config: wgpu::SurfaceConfiguration,
    shop: Shop,
    sim: Sim,
    view: View,
    tally: Tally,
    watch: Option<Stopwatch>,
    timing: bool,
    laps: Vec<(&'static str, f32)>,
    camera: Camera,
    home: Camera,
    pace: Arc<Pace>,
    failures: Arc<Mutex<Vec<String>>>,
    last_ray: Option<([f32; 3], f64)>,
    max_side: u32,
    photo: Option<(wgpu::Buffer, u32, Arc<AtomicU32>)>,
    /// Particles on their way back, to be saved, and how coarsely.
    saving: Option<(wgpu::Buffer, f32, Arc<AtomicU32>)>,
    past: Vec<Snapshot>,
    next: Vec<Snapshot>,
    pick: Pick,
}

/// A body as a row of numbers, for the page: shape, 3 measures, place, turn,
/// speed, density, temperature, heat capacity, exchange, colour, look, hold,
/// hinge point, hinge axis, mate, motor speed, motor strength, wind, fuel, how
/// hard it burns.
const ROW: usize = 34;
fn row(s: &Solid, b: Option<&Body>) -> Vec<f32> {
    let (code, d) = match s.shape {
        Shape::Sphere { r } => (1.0, [r, r, r]),
        Shape::Box { half } => (2.0, half),
        Shape::Ring { r, tube } => (3.0, [r, tube, 0.0]),
        Shape::Cylinder { r, half } => (4.0, [r, half, 0.0]),
        Shape::Wheel { r, half } => (5.0, [r, half, 0.0]),
        Shape::Propeller { r, chord } => (6.0, [r, chord, 0.0]),
        Shape::Basin { half } => (7.0, half),
        Shape::Pipe { r, half } => (8.0, [r, half, 0.0]),
        Shape::Fan { r, half } => (9.0, [r, half, 0.0]),
    };
    let none = Hinge { at: s.pos, axis: [0.0, 1.0, 0.0], on: None, speed: 0.0, torque: 0.0 };
    let (hold, j) = match s.hold {
        Hold::Free => (0.0, none),
        Hold::Fixed => (1.0, none),
        Hold::Hinge(j) => (2.0, j),
        Hold::Locked { to } => (3.0, Hinge { on: Some(to), ..none }),
    };
    let mut v = vec![code];
    v.extend(d);
    v.extend(s.pos);
    v.extend(s.turn);
    v.extend(s.vel);
    v.extend([s.density, s.temp, s.heat_cap, s.exchange]);
    v.extend(s.color);
    v.extend([s.look as f32, hold]);
    v.extend(j.at);
    v.extend(j.axis);
    v.extend([j.on.map_or(-1.0, |i| i as f32), j.speed, j.torque, s.wind]);
    v.extend(b.map_or([1.0, 0.0], |b| [b.fuel, b.burn]));
    debug_assert_eq!(v.len(), ROW);
    v
}

fn solid_of(v: &[f32]) -> Solid {
    let three = |i: usize| [v[i], v[i + 1], v[i + 2]];
    let [a, b, c] = three(1);
    let shape = match v[0] as u32 {
        1 => Shape::Sphere { r: a },
        3 => Shape::Ring { r: a, tube: b },
        4 => Shape::Cylinder { r: a, half: b },
        5 => Shape::Wheel { r: a, half: b },
        6 => Shape::Propeller { r: a, chord: b },
        7 => Shape::Basin { half: [a, b, c] },
        8 => Shape::Pipe { r: a, half: b },
        9 => Shape::Fan { r: a, half: b },
        _ => Shape::Box { half: [a, b, c] },
    };
    let on = (v[28] >= 0.0).then_some(v[28] as usize);
    let hold = match v[21] as u32 {
        1 => Hold::Fixed,
        2 => Hold::Hinge(Hinge { at: three(22), axis: three(25), on, speed: v[29], torque: v[30] }),
        3 => on.map_or(Hold::Fixed, |to| Hold::Locked { to }),
        _ => Hold::Free,
    };
    Solid {
        shape,
        pos: three(4),
        turn: three(7),
        vel: three(10),
        density: v[13],
        temp: v[14],
        heat_cap: v[15],
        exchange: v[16],
        color: three(17),
        look: v[20] as u32,
        hold,
        wind: v[31],
    }
}

fn tap_of(v: &[f32]) -> Tap {
    Tap {
        kind: Kind::from(v[0] as u32),
        temp: v[1],
        pos: [v[2], v[3], v[4]],
        dir: [v[5], v[6], v[7]],
        radius: v[8],
        speed: v[9],
    }
}

fn fail(e: impl std::fmt::Display) -> JsValue {
    JsValue::from_str(&e.to_string())
}

#[wasm_bindgen]
impl App {
    /// Starts the GPU and loads a scene. Fails when WebGPU is missing.
    pub async fn start(
        canvas: web_sys::HtmlCanvasElement,
        scene: String,
        h: f32,
    ) -> Result<App, JsValue> {
        console_error_panic_hook::set_once();
        let (wide, high) = (canvas.width().max(1), canvas.height().max(1));
        let instance = wgpu::Instance::new(wgpu::InstanceDescriptor::new_without_display_handle());
        let surface = instance.create_surface(wgpu::SurfaceTarget::Canvas(canvas)).map_err(fail)?;
        let adapter = instance
            .request_adapter(&wgpu::RequestAdapterOptions {
                power_preference: wgpu::PowerPreference::HighPerformance,
                compatible_surface: Some(&surface),
                ..Default::default()
            })
            .await
            .map_err(fail)?;
        // The big sizes need bigger buffers than every device must offer, so
        // ask for all this one has.
        let have = adapter.limits();
        let limits = wgpu::Limits {
            max_storage_buffer_binding_size: have.max_storage_buffer_binding_size,
            max_buffer_size: have.max_buffer_size,
            ..Default::default()
        };
        let (device, queue) = adapter
            .request_device(&wgpu::DeviceDescriptor {
                required_features: adapter.features() & wgpu::Features::TIMESTAMP_QUERY,
                required_limits: limits,
                ..Default::default()
            })
            .await
            .map_err(fail)?;
        let failures = Arc::new(Mutex::new(Vec::<String>::new()));
        let note = failures.clone();
        device.on_uncaptured_error(Arc::new(move |e: wgpu::Error| {
            // Keep the first few different ones: one report should be enough
            // to find everything a browser objects to.
            let text = e.to_string();
            let mut all = note.lock().unwrap();
            if all.len() < 6 && !all.contains(&text) {
                all.push(text);
            }
        }));
        let max_side = device.limits().max_texture_dimension_2d;
        let mut config = surface
            .get_default_config(&adapter, wide.min(max_side), high.min(max_side))
            .ok_or_else(|| JsValue::from_str("this GPU cannot draw to a canvas"))?;
        config.format = config.format.remove_srgb_suffix();
        config.view_formats = vec![];
        surface.configure(&device, &config);

        let s = scenes::by_name(&scene, h).ok_or_else(|| JsValue::from_str("unknown scene"))?;
        let shop = Shop::new(&device);
        let sim = Sim::new(&shop, &s);
        let view = View::new(&shop, &sim, config.format);
        let tally = Tally::new(&shop, &sim);
        let watch = Stopwatch::new(&device, &queue);
        let home = scenes::camera(&s);
        let mut app = App {
            device,
            queue,
            surface,
            config,
            shop,
            sim,
            view,
            tally,
            watch,
            timing: false,
            laps: Vec::new(),
            camera: home,
            home,
            pace: Default::default(),
            failures,
            last_ray: None,
            max_side,
            photo: None,
            saving: None,
            past: Vec::new(),
            next: Vec::new(),
            pick: Pick::default(),
        };
        app.fit(0.0);
        Ok(app)
    }

    fn enter(&mut self, mut s: Scene) {
        // Room to pour more in, as far as the GPU has any: enough to fill the
        // tank to two thirds.
        let most = (self.device.limits().max_storage_buffer_binding_size / 64) as f32;
        let cells = s.cells.iter().map(|&x| x as f32).product::<f32>();
        s.capacity = (cells * 8.0 * 0.66).clamp(60_000.0, most * 0.98) as u32;
        let (scale, lamp) = (self.view.scale, self.view.lamp);
        self.sim = Sim::new(&self.shop, &s);
        self.view = View::new(&self.shop, &self.sim, self.config.format);
        (self.view.scale, self.view.lamp) = (scale, lamp);
        self.tally = Tally::new(&self.shop, &self.sim);
        self.home.target = scenes::camera(&s).target;
        self.pick = Pick::default();
        self.saving = None;
    }

    /// Opens one of the scenes that come with it, at this cell size.
    pub fn load(&mut self, scene: &str, h: f32) -> bool {
        let Some(mut s) = scenes::by_name(scene, h) else { return false };
        // In a sandbox heat has to be on, whatever the scene was made to show.
        s.heat_speed = s.heat_speed.max(60.0);
        (s.air_loss, s.steam) = (15.0, true);
        self.enter(s);
        true
    }

    /// Opens a saved world. `room` is its width, height, depth, gravity, air
    /// temperature, heat speed, 1 if heat gets out, toughness; `map` is what
    /// `saved` gave.
    #[allow(clippy::too_many_arguments)]
    pub fn open(
        &mut self,
        room: &[f32],
        bodies: &[f32],
        taps: &[f32],
        drains: &[f32],
        map: &[u8],
        h: f32,
    ) {
        let mut s = Scene::new([0, 1, 2].map(|k| (room[k] / h).round().max(4.0) as u32), h);
        (s.gravity, s.air_temp, s.heat_speed) = (room[3], room[4], room[5]);
        if room[6] > 0.5 {
            (s.air_loss, s.steam) = (15.0, true);
        }
        s.toughness = room[7];
        s.solids = bodies.chunks_exact(ROW).map(solid_of).collect();
        s.taps = taps.chunks_exact(10).map(tap_of).collect();
        s.drains = drains
            .chunks_exact(4)
            .map(|v| Drain { pos: [v[0], v[1], v[2]], radius: v[3] })
            .collect();
        if map.len() > 3 {
            let n = [map[0] as u32, map[1] as u32, map[2] as u32];
            let total = (n[0] * n[1] * n[2]) as usize;
            if map.len() >= 3 + 2 * total {
                let (what, warm) = map[3..3 + 2 * total].split_at(total);
                s.voxels = Some(Voxels { n, what: what.into(), warm: warm.into() });
            }
        }
        self.enter(s);
        for (i, v) in bodies.chunks_exact(ROW).enumerate() {
            if v[0] < 0.5 {
                // Nobody home. The slot stays, so that hinges still find their mates.
                self.sim.remove_solid(&self.queue, i);
            } else {
                self.carry_fire(i, v);
            }
        }
    }

    fn carry_fire(&mut self, slot: usize, v: &[f32]) {
        if (0.0..1.0).contains(&v[32]) || v[33] > 0.0 {
            self.sim.relight(&self.queue, slot, v[32], v[33]);
        }
    }

    /// The first argument of `open`, for the world as it is.
    pub fn room(&self) -> Vec<f32> {
        let s = self.sim.scene();
        let [w, h, d] = s.size();
        vec![
            w,
            h,
            d,
            s.gravity,
            s.air_temp,
            s.heat_speed,
            (s.air_loss > 0.0) as u32 as f32,
            s.toughness,
        ]
    }

    /// All bodies, slot by slot; an empty slot starts with 0.
    pub fn bodies(&self) -> Vec<f32> {
        let all = self.sim.bodies();
        let last = all.iter().rposition(|b| b.shape != 0).map_or(0, |i| i + 1);
        let one = |i| match self.sim.solid(i) {
            Some(s) => row(&s, Some(&all[i])),
            None => vec![0.0; ROW],
        };
        (0..last).flat_map(one).collect()
    }

    pub fn body(&self, slot: usize) -> Option<Vec<f32>> {
        Some(row(&self.sim.solid(slot)?, Some(&self.sim.bodies()[slot])))
    }

    /// Adds a body. Returns its slot, or -1 when there are too many.
    pub fn add_body(&mut self, v: &[f32]) -> i32 {
        let Some(i) = self.sim.add_solid(&self.queue, &solid_of(v)) else { return -1 };
        self.carry_fire(i, v);
        i as i32
    }

    /// Swaps a body for another version of itself; it keeps its place.
    pub fn change_body(&mut self, slot: usize, v: &[f32]) {
        self.sim.change_solid(&self.queue, slot, &solid_of(v));
    }

    /// Puts it there, at rest.
    pub fn place_body(&mut self, slot: usize, x: f32, y: f32, z: f32) {
        let rot = self.sim.bodies()[slot].rot;
        self.sim.place(&self.queue, slot, [x, y, z], rot);
    }

    /// Turns it by an angle about an axis of the room, on the spot.
    pub fn turn_body(&mut self, slot: usize, x: f32, y: f32, z: f32, angle: f32) {
        let b = self.sim.bodies()[slot];
        let (s, c) = (angle * 0.5).sin_cos();
        self.sim.place(&self.queue, slot, b.pos, mul([x * s, y * s, z * s, c], b.rot));
    }

    /// How fast it turns, radians a second.
    pub fn spin_of(&self, slot: usize) -> f32 {
        self.sim.bodies()[slot].spin.iter().map(|x| x * x).sum::<f32>().sqrt()
    }

    pub fn remove_body(&mut self, slot: usize) {
        self.sim.remove_solid(&self.queue, slot);
    }

    /// The nearest body under this point of the window, -1 if there is none.
    pub fn body_at(&self, x: f32, y: f32) -> i32 {
        let (ro, rd) = self.camera.ray(x, y, self.aspect());
        let h = self.sim.scene().h;
        let (mut best, mut near) = (-1, f32::MAX);
        for (i, b) in self.sim.bodies().iter().enumerate().filter(|(_, b)| b.shape != 0) {
            let r: [f32; 3] = std::array::from_fn(|k| b.pos[k] - ro[k]);
            let dot = |a: [f32; 3], b: [f32; 3]| a[0] * b[0] + a[1] * b[1] + a[2] * b[2];
            let along = dot(r, rd);
            let miss = dot(r, r) - along * along;
            let big = b.radius * b.radius;
            if miss > big {
                continue;
            }
            let half = (big - miss).sqrt();
            let Some(s) = self.sim.solid(i) else { continue };
            let mut t = (along - half).max(0.0);
            while t < (along + half).min(near) {
                let p = std::array::from_fn(|k| ro[k] + rd[k] * t);
                let d = s.distance(p, h);
                if d < 0.004 {
                    (best, near) = (i as i32, t);
                    break;
                }
                t += d.max(0.003);
            }
        }
        best
    }

    /// Taps as rows of ten: kind, temperature, place, direction, radius, speed.
    pub fn taps(&self) -> Vec<f32> {
        self.sim
            .taps()
            .iter()
            .flat_map(|t| {
                let ([x, y, z], [a, b, c]) = (t.pos, t.dir);
                [t.kind as u32 as f32, t.temp, x, y, z, a, b, c, t.radius, t.speed]
            })
            .collect()
    }

    pub fn set_taps(&mut self, v: &[f32]) {
        self.sim.set_taps(v.chunks_exact(10).map(tap_of).collect());
    }

    /// Drains as rows of four: place and radius.
    pub fn drains(&self) -> Vec<f32> {
        let all = &self.sim.scene().drains;
        all.iter().flat_map(|d| [d.pos[0], d.pos[1], d.pos[2], d.radius]).collect()
    }

    pub fn set_drains(&mut self, v: &[f32]) {
        let one = |v: &[f32]| Drain { pos: [v[0], v[1], v[2]], radius: v[3] };
        self.sim.set_drains(v.chunks_exact(4).map(one).collect());
    }

    /// Pours from here, like a tap in the hand. Nothing stops it.
    pub fn pour(&mut self, v: Option<Vec<f32>>) {
        self.sim.pour(v.map(|v| tap_of(&v)));
    }

    /// Up to four probes, as places one after another.
    pub fn set_probes(&mut self, v: &[f32]) {
        let at: Vec<[f32; 3]> = v.chunks_exact(3).map(|p| [p[0], p[1], p[2]]).collect();
        self.sim.set_probes(&at);
    }

    pub fn set_room(&mut self, gravity: f32, air: f32, open: bool) {
        self.sim.set_room(gravity, air, open);
    }

    /// How bright the lamps are.
    pub fn lamp(&mut self, x: f32) {
        self.view.lamp = x;
    }

    /// Adds a box of material. False when there is no more room.
    #[allow(clippy::too_many_arguments)]
    pub fn add_block(&mut self, kind: u32, temp: f32, min: &[f32], max: &[f32]) -> bool {
        let h = self.sim.scene().h;
        let snap = |x: f32| (x * 2.0 / h).round() * h / 2.0;
        let b = Block {
            kind: Kind::from(kind),
            min: std::array::from_fn(|k| snap(min[k])),
            max: std::array::from_fn(|k| snap(max[k])),
            temp,
        };
        self.sim.add_block(&self.queue, &b)
    }

    // ---- going back -------------------------------------------------------

    fn keep(&self) -> Snapshot {
        let mut e = self.device.create_command_encoder(&Default::default());
        let s = self.sim.snapshot(&self.shop, &mut e);
        self.queue.submit([e.finish()]);
        s
    }

    /// Remembers the world as it is, before a change. `budget` in megabytes.
    pub fn mark(&mut self, budget: f32) {
        self.next.clear();
        self.past.push(self.keep());
        let most = (budget * 1e6) as u64;
        while self.past.len() > 1 && self.past.iter().map(|s| s.bytes).sum::<u64>() > most {
            self.past.remove(0);
        }
    }

    fn go(&mut self, to: Snapshot) {
        if !self.sim.fits(&to) {
            let (scale, lamp) = (self.view.scale, self.view.lamp);
            self.sim = Sim::new(&self.shop, &to.scene());
            self.view = View::new(&self.shop, &self.sim, self.config.format);
            (self.view.scale, self.view.lamp) = (scale, lamp);
            self.tally = Tally::new(&self.shop, &self.sim);
            self.home.target = scenes::camera(&to.scene()).target;
        }
        let mut e = self.device.create_command_encoder(&Default::default());
        self.sim.restore(&mut e, &to);
        self.queue.submit([e.finish()]);
    }

    pub fn undo(&mut self) -> bool {
        let Some(to) = self.past.pop() else { return false };
        self.next.push(self.keep());
        self.go(to);
        true
    }

    pub fn redo(&mut self) -> bool {
        let Some(to) = self.next.pop() else { return false };
        self.past.push(self.keep());
        self.go(to);
        true
    }

    /// How many steps there are to go back, and forward again.
    pub fn steps(&self) -> Vec<u32> {
        vec![self.past.len() as u32, self.next.len() as u32]
    }

    /// Forgets them, when another world is opened.
    pub fn forget(&mut self) {
        self.past.clear();
        self.next.clear();
    }

    // ---- saving -------------------------------------------------------------

    /// Starts reading back what is in the tank, for a map of cubes `step`
    /// metres wide. Collect it with `saved`.
    pub fn save(&mut self, step: f32) {
        let size = self.sim.count() as u64 * size_of::<Particle>() as u64;
        let to = self.device.create_buffer(&wgpu::BufferDescriptor {
            label: Some("saved"),
            size: size.max(64),
            usage: wgpu::BufferUsages::MAP_READ | wgpu::BufferUsages::COPY_DST,
            mapped_at_creation: false,
        });
        let mut e = self.device.create_command_encoder(&Default::default());
        if size > 0 {
            e.copy_buffer_to_buffer(self.sim.particle_buffer(), 0, &to, 0, size);
        }
        self.queue.submit([e.finish()]);
        let ready = Arc::new(AtomicU32::new(0));
        let flag = ready.clone();
        to.slice(..).map_async(wgpu::MapMode::Read, move |r| {
            flag.store(if r.is_ok() { 1 } else { 2 }, Ordering::Release);
        });
        self.saving = Some((to, step, ready));
    }

    /// The map, once it is ready: three bytes of size, then what is in each
    /// cube, then how warm it is.
    pub fn saved(&mut self) -> Option<Vec<u8>> {
        let (buffer, step, ready) = self.saving.as_ref()?;
        if ready.load(Ordering::Acquire) != 1 {
            return None;
        }
        let v = {
            let view = buffer.slice(..).get_mapped_range().ok()?;
            let p: Vec<Particle> = bytemuck::pod_collect_to_vec(&view);
            let s = self.sim.scene();
            Voxels::of(&p, s.size(), s.h, step.max(s.h))
        };
        self.saving = None;
        let mut out = v.n.map(|x| x as u8).to_vec();
        out.extend(v.what);
        out.extend(v.warm);
        Some(out)
    }

    /// Is this GPU allowed to hold a tank of cells this small?
    pub fn holds(&self, h: f32) -> bool {
        let size = self.sim.scene().size();
        let slots: f64 = size.iter().map(|&x| (x / h).round() as f64 + 2.0).product();
        let particles = (3.6 * 1.13 * 2.0) / (h as f64).powi(3) * 8.0;
        let most = self.device.limits().max_storage_buffer_binding_size as f64;
        slots * 176.0 < most && particles * 64.0 < most && particles < MAX_PARTICLES as f64
    }

    /// The same for a world about to be opened: a room of this size, filled as
    /// this map has it.
    pub fn fits(&self, room: &[f32], map: &[u8], h: f32) -> bool {
        let slots: f64 = room[..3].iter().map(|&x| (x / h).round() as f64 + 2.0).product();
        let cubes = map.get(3..3 + map.len().saturating_sub(3) / 2).unwrap_or(&[]);
        let full =
            cubes.iter().map(|&c| (c >> 4) as f64 / 15.0).sum::<f64>() / cubes.len().max(1) as f64;
        let volume: f64 = room[..3].iter().map(|&x| x as f64).product();
        let particles = full * volume / (h as f64).powi(3) * 8.0;
        let most = self.device.limits().max_storage_buffer_binding_size as f64;
        slots * 176.0 < most
            && particles * 64.0 < most * 0.95
            && particles < MAX_PARTICLES as f64 * 1.02
    }

    /// How many more particles the tank can take.
    pub fn left(&self) -> u32 {
        self.sim.room()
    }

    /// How many particles the main scene has at this cell size, roughly.
    pub fn particles_at(&self, h: f32) -> f32 {
        3.6 * 1.1 * 2.0 / h.powi(3) * 8.0
    }

    /// Side of the traced picture as a share of the canvas.
    pub fn sharpness(&mut self, share: f32) {
        self.view.scale = share;
    }

    /// Turns the per-stage timers on or off. False if there are none.
    pub fn time_stages(&mut self, on: bool) -> bool {
        self.timing = on;
        self.laps.clear();
        self.watch.is_some()
    }

    /// Milliseconds per stage of the last timed frame, as `name=ms;...`.
    pub fn laps(&mut self) -> Option<String> {
        if self.laps.is_empty() {
            return None;
        }
        let all = std::mem::take(&mut self.laps);
        Some(all.iter().map(|(n, ms)| format!("{n}={ms:.4}")).collect::<Vec<_>>().join(";"))
    }

    pub fn resize(&mut self, w: u32, h: u32) {
        let (w, h) = (w.clamp(1, self.max_side), h.clamp(1, self.max_side));
        if (w, h) != (self.config.width, self.config.height) {
            self.config.width = w;
            self.config.height = h;
            self.surface.configure(&self.device, &self.config);
        }
    }

    fn aspect(&self) -> f32 {
        self.config.width as f32 / self.config.height as f32
    }

    /// Frames the tank in the part of the window above the controls, which
    /// cover `taken` of its height.
    pub fn fit(&mut self, taken: f32) {
        let free = (1.0 - taken).max(0.35);
        self.camera = self.home;
        self.camera.lift = taken;
        self.camera.distance = self.home.distance * (1.5 / self.aspect()).max(1.02 / free).min(3.2);
    }

    /// Moves time forward by `seconds` (0 to only draw) and draws.
    pub fn frame(&mut self, seconds: f32, draw: bool) {
        let mut e = self.device.create_command_encoder(&Default::default());
        let mut watch = self.watch.as_mut().filter(|_| self.timing);
        if let Some(w) = watch.as_mut() {
            w.begin();
        }
        if seconds > 0.0 {
            let n = self.sim.substeps_for(seconds);
            self.sim.advance_timed(&self.queue, &mut e, seconds, n, watch.as_deref_mut());
        } else {
            self.sim.peek(&self.queue, &mut e);
        }
        self.tally.encode(&mut e, &self.sim);
        // Oil and such are drawn with things that are not there otherwise.
        if self.sim.wants_more() && !self.view.has_more() {
            let (scale, lamp) = (self.view.scale, self.view.lamp);
            self.view = View::new(&self.shop, &self.sim, self.config.format);
            (self.view.scale, self.view.lamp) = (scale, lamp);
        }
        let mut shown = None;
        if draw {
            use wgpu::CurrentSurfaceTexture as T;
            match self.surface.get_current_texture() {
                T::Success(t) | T::Suboptimal(t) => {
                    let target = t.texture.create_view(&Default::default());
                    let size = [self.config.width, self.config.height];
                    self.view.draw_timed(
                        &self.shop,
                        &self.queue,
                        &mut e,
                        &self.sim,
                        &self.camera,
                        &target,
                        size,
                        watch.as_deref_mut(),
                    );
                    shown = Some(t);
                }
                _ => self.surface.configure(&self.device, &self.config),
            }
        }
        if let Some(w) = watch.as_mut() {
            w.end(&mut e);
        }
        let sent = now();
        self.queue.submit([e.finish()]);
        if let Some(t) = shown {
            self.queue.present(t);
        }
        if let Some(laps) = watch.and_then(|w| w.poll()) {
            self.laps = laps;
        }
        self.pace.in_flight.fetch_add(1, Ordering::AcqRel);
        let pace = self.pace.clone();
        self.queue.on_submitted_work_done(move || {
            let done = now();
            let began = f64::from_bits(pace.last_done.load(Ordering::Acquire)).max(sent);
            pace.busy_ms.store((done - began).to_bits(), Ordering::Release);
            pace.last_done.store(done.to_bits(), Ordering::Release);
            pace.in_flight.fetch_sub(1, Ordering::AcqRel);
        });
    }

    /// Draws the current view into memory. Collect it with `picture`.
    pub fn take_picture(&mut self) {
        let [w, h] = [self.config.width, self.config.height];
        let size = wgpu::Extent3d { width: w, height: h, depth_or_array_layers: 1 };
        let t = self.device.create_texture(&wgpu::TextureDescriptor {
            label: Some("picture"),
            size,
            mip_level_count: 1,
            sample_count: 1,
            dimension: wgpu::TextureDimension::D2,
            format: self.config.format,
            usage: wgpu::TextureUsages::RENDER_ATTACHMENT | wgpu::TextureUsages::COPY_SRC,
            view_formats: &[],
        });
        let row = (w * 4).next_multiple_of(256);
        let to = self.device.create_buffer(&wgpu::BufferDescriptor {
            label: Some("picture"),
            size: (row * h) as u64,
            usage: wgpu::BufferUsages::MAP_READ | wgpu::BufferUsages::COPY_DST,
            mapped_at_creation: false,
        });
        let mut e = self.device.create_command_encoder(&Default::default());
        let target = t.create_view(&Default::default());
        self.view.draw(&self.shop, &self.queue, &mut e, &self.sim, &self.camera, &target, [w, h]);
        e.copy_texture_to_buffer(
            t.as_image_copy(),
            wgpu::TexelCopyBufferInfo {
                buffer: &to,
                layout: wgpu::TexelCopyBufferLayout {
                    offset: 0,
                    bytes_per_row: Some(row),
                    rows_per_image: None,
                },
            },
            size,
        );
        self.queue.submit([e.finish()]);
        let ready = Arc::new(AtomicU32::new(0));
        let flag = ready.clone();
        to.slice(..).map_async(wgpu::MapMode::Read, move |r| {
            flag.store(if r.is_ok() { 1 } else { 2 }, Ordering::Release);
        });
        self.photo = Some((to, row, ready));
    }

    /// RGBA pixels of the last picture taken, once it is ready.
    pub fn picture(&mut self) -> Option<Vec<u8>> {
        let (buffer, row, ready) = self.photo.as_ref()?;
        if ready.load(Ordering::Acquire) != 1 {
            return None;
        }
        let swap = self.config.format == wgpu::TextureFormat::Bgra8Unorm;
        let mut out = Vec::new();
        {
            let data = buffer.slice(..).get_mapped_range().ok()?;
            for line in data.chunks(*row as usize) {
                for p in line[..self.config.width as usize * 4].chunks(4) {
                    out.extend(if swap {
                        [p[2], p[1], p[0], 255]
                    } else {
                        [p[0], p[1], p[2], 255]
                    });
                }
            }
        }
        self.photo = None;
        Some(out)
    }

    /// Frames sent to the GPU that have not finished.
    pub fn in_flight(&self) -> u32 {
        self.pace.in_flight.load(Ordering::Acquire)
    }

    /// GPU milliseconds the last finished frame took.
    pub fn busy_ms(&self) -> f64 {
        f64::from_bits(self.pace.busy_ms.load(Ordering::Acquire))
    }

    /// Everything the GPU has refused so far, one per line.
    pub fn failure(&self) -> Option<String> {
        let all = self.failures.lock().ok()?;
        (!all.is_empty()).then(|| all.join("\n"))
    }

    pub fn particles(&self) -> u32 {
        self.sim.count()
    }

    pub fn substeps(&self, seconds: f32) -> u32 {
        self.sim.substeps_for(seconds)
    }

    /// New totals, when they have come back from the GPU: mass of water, ice,
    /// sand, jelly, oil, honey, lava, rock, steam; water temperature; heat in
    /// warm water, melting, cold ice, steam, other, bodies; hottest body;
    /// bonds broken; typical top speed; then four numbers for each probe:
    /// temperature, pressure, speed, level.
    pub fn totals(&mut self) -> Option<Vec<f32>> {
        let t = self.tally.poll()?;
        self.sim.heed(&t);
        self.pick = t.pick;
        let hot = t.bodies.iter().filter(|b| b.present && b.conducts).map(|b| b.temp);
        let mut v = vec![
            t.water,
            t.ice,
            t.sand,
            t.jelly,
            t.oil,
            t.honey,
            t.lava,
            t.rock,
            t.steam,
            t.water_temp(),
            t.warm_water,
            t.melting,
            t.cold_ice,
            t.steaming,
            t.other,
            t.body_heat(),
            hot.fold(-273.0, f32::max),
            t.snaps as f32,
            t.speed.min(9.0),
        ];
        v.extend(t.probes.iter().flat_map(|p| [p.temp, p.pressure, p.speed, p.level]));
        Some(v)
    }

    /// What is under the cursor, a few frames ago: place, body or -1, and 0
    /// for nothing, 1 for something, 2 for floor or wall.
    pub fn picked(&self) -> Vec<f32> {
        let [x, y, z] = self.pick.pos;
        vec![x, y, z, self.pick.body as f32, self.pick.hit as f32]
    }

    /// Where a point of the room is in the window (-1 to 1 each way), and how
    /// far away; behind the camera that is negative.
    pub fn project(&self, x: f32, y: f32, z: f32) -> Vec<f32> {
        self.camera.project([x, y, z], self.aspect()).to_vec()
    }

    /// The line of sight through a point of the window: start and direction.
    pub fn ray(&self, x: f32, y: f32) -> Vec<f32> {
        let (o, d) = self.camera.ray(x, y, self.aspect());
        [o, d].concat()
    }

    /// Yaw, pitch, distance and what it looks at.
    pub fn view_from(&self) -> Vec<f32> {
        let c = &self.camera;
        vec![c.yaw, c.pitch, c.distance, c.target[0], c.target[1], c.target[2]]
    }

    pub fn look_from(&mut self, v: &[f32]) {
        let c = &mut self.camera;
        (c.yaw, c.pitch, c.distance, c.target) = (v[0], v[1], v[2], [v[3], v[4], v[5]]);
    }

    /// Slides the view sideways and up, in windows.
    pub fn pan(&mut self, dx: f32, dy: f32) {
        let (_, right, up, _) = self.camera.axes();
        let k = self.camera.distance * (self.camera.fov * 0.5).tan() * 2.0;
        let size = self.sim.scene().size();
        for a in 0..3 {
            let x = self.camera.target[a] - (right[a] * dx * self.aspect() - up[a] * dy) * k;
            self.camera.target[a] = x.clamp(-0.3, size[a] + 0.3);
        }
    }

    pub fn orbit(&mut self, dx: f32, dy: f32) {
        self.camera.yaw -= dx * 3.2;
        self.camera.pitch = (self.camera.pitch + dy * 2.4).clamp(-0.12, 1.35);
    }

    pub fn zoom(&mut self, by: f32) {
        self.camera.distance = (self.camera.distance * by).clamp(0.9, 16.0);
    }

    /// Is this point of the window over the tank? x and y run from -1 to 1.
    pub fn over_tank(&self, x: f32, y: f32) -> bool {
        let (ro, rd) = self.camera.ray(x, y, self.aspect());
        self.sim.scene().hit_by(ro, rd, self.view.rim + 0.7)
    }

    /// Holds a tool on whatever is under the cursor: 0 push or grab, 1 heat,
    /// 2 freeze, 3 erase, 4 cut, 5 only look.
    pub fn press(&mut self, tool: u32, x: f32, y: f32, start: bool) {
        let (ro, rd) = self.camera.ray(x, y, self.aspect());
        let t = now();
        let turn = match self.last_ray {
            Some((old, when)) if !start && t > when => {
                let dt = ((t - when) / 1000.0).max(0.004) as f32;
                std::array::from_fn(|k| ((rd[k] - old[k]) / dt).clamp(-3.0, 3.0))
            }
            _ => [0.0; 3],
        };
        self.last_ray = Some((rd, t));
        const ALL: [Tool; 6] =
            [Tool::Push, Tool::Heat, Tool::Freeze, Tool::Erase, Tool::Cut, Tool::Look];
        let tool = ALL[tool.min(5) as usize];
        self.sim.press(tool, ro, rd, turn, start);
    }

    pub fn release(&mut self) {
        self.sim.release();
        self.last_ray = None;
    }

    /// How far the tools reach, metres.
    pub fn reach(&mut self, r: f32) {
        self.sim.set_tool_radius(r);
    }

    pub fn heat_speed(&mut self, x: f32) {
        self.sim.set_heat_speed(x);
    }
}
