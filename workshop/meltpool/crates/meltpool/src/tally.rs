//! Reads totals back from the GPU without ever waiting for it.

use crate::shop::Shop;
use crate::sim::Sim;
use crate::types::*;
use std::sync::atomic::{AtomicU32, Ordering};
use std::sync::Arc;

/// Masses in cells of water, heat in degree-cells.
#[derive(Clone, Debug, Default)]
pub struct Totals {
    pub water: f32,
    pub ice: f32,
    pub steam: f32,
    pub sand: f32,
    pub jelly: f32,
    pub oil: f32,
    pub honey: f32,
    pub lava: f32,
    pub rock: f32,
    /// How many free places there are in the list of particles.
    pub gone: u32,
    /// How many bonds in ice and rock have broken since the start.
    pub snaps: u32,
    /// How many particles there were.
    pub count: u32,
    pub probes: [ProbeReading; 4],
    /// Heat held as warmth of liquid water, above 0 C.
    pub warm_water: f32,
    /// Heat spent on melting.
    pub melting: f32,
    /// Heat missing from ice below 0 C (negative).
    pub cold_ice: f32,
    /// Heat spent on making steam.
    pub steaming: f32,
    pub other: f32,
    /// A speed that all but one in a thousand particles stay under, m/s.
    pub speed: f32,
    pub bodies: Vec<BodyReading>,
    /// All there is to know about each.
    pub raw: Vec<Body>,
    /// What the cursor points at.
    pub pick: Pick,
    pub(crate) edits: u32,
    pub(crate) epoch: u32,
}

#[derive(Clone, Copy, Debug, Default)]
pub struct ProbeReading {
    /// Degrees C.
    pub temp: f32,
    /// Pressure above that of the air, kPa.
    pub pressure: f32,
    /// m/s.
    pub speed: f32,
    /// Height of the topmost surface in line with it, metres.
    pub level: f32,
}

#[derive(Clone, Copy, Debug, Default)]
pub struct BodyReading {
    pub present: bool,
    /// Whether it takes part in heat at all (crates do not).
    pub conducts: bool,
    pub temp: f32,
    pub heat: f32,
    pub pos: [f32; 3],
    pub speed: f32,
}

impl Totals {
    /// Average temperature of the liquid water.
    pub fn water_temp(&self) -> f32 {
        self.warm_water / self.water.max(1e-6)
    }

    pub fn body_heat(&self) -> f32 {
        self.bodies.iter().map(|b| b.heat).sum()
    }
}

const IDLE: u32 = 0;
const COPIED: u32 = 1;
const WAITING: u32 = 2;
const READY: u32 = 3;
const SUMS: u64 = 256;
const BODIES: u64 = (MAX_BODIES * size_of::<Body>() + size_of::<Pick>()) as u64;

pub struct Tally {
    sums: wgpu::Buffer,
    staging: wgpu::Buffer,
    bind: wgpu::BindGroup,
    pipelines: [wgpu::ComputePipeline; 2],
    state: Arc<AtomicU32>,
    /// Particles there were when the count was made.
    count: AtomicU32,
    /// And how much had been changed from this side.
    marks: [AtomicU32; 2],
}

impl Tally {
    pub fn new(shop: &Shop, sim: &Sim) -> Self {
        let device = &shop.device;
        use wgpu::BufferUsages as U;
        let sums = device.create_buffer(&wgpu::BufferDescriptor {
            label: Some("totals"),
            size: SUMS,
            usage: U::STORAGE | U::COPY_SRC | U::COPY_DST,
            mapped_at_creation: false,
        });
        let staging = device.create_buffer(&wgpu::BufferDescriptor {
            label: Some("totals readback"),
            size: SUMS + BODIES,
            usage: U::MAP_READ | U::COPY_DST,
            mapped_at_creation: false,
        });
        let module = shop.module("tally", &[include_str!("shaders/tally.wgsl")]);
        let slot = |binding, ty| wgpu::BindGroupLayoutEntry {
            binding,
            visibility: wgpu::ShaderStages::COMPUTE,
            ty: wgpu::BindingType::Buffer { ty, has_dynamic_offset: false, min_binding_size: None },
            count: None,
        };
        let layout = shop.layout(
            "tally",
            &[
                slot(0, wgpu::BufferBindingType::Uniform),
                slot(1, wgpu::BufferBindingType::Storage { read_only: true }),
                slot(2, wgpu::BufferBindingType::Storage { read_only: false }),
                slot(3, wgpu::BufferBindingType::Storage { read_only: true }),
                slot(4, wgpu::BufferBindingType::Storage { read_only: true }),
            ],
        );
        let entries = [
            (0, &sim.params_buf),
            (1, &sim.particle_buf),
            (2, &sums),
            (3, &sim.grid_buf),
            (4, &sim.sum_buf),
        ]
        .map(|(binding, b)| wgpu::BindGroupEntry { binding, resource: b.as_entire_binding() });
        let bind = device.create_bind_group(&wgpu::BindGroupDescriptor {
            label: Some("tally"),
            layout: &layout,
            entries: &entries,
        });
        let pipelines = ["tally", "read_probes"].map(|e| shop.compute(&module, "tally", e));
        Self {
            sums,
            staging,
            bind,
            pipelines,
            state: Arc::new(AtomicU32::new(IDLE)),
            count: AtomicU32::new(0),
            marks: Default::default(),
        }
    }

    /// Records a new count, unless the last one is still on its way back.
    pub fn encode(&self, encoder: &mut wgpu::CommandEncoder, sim: &Sim) {
        if self.state.load(Ordering::Acquire) != IDLE {
            return;
        }
        encoder.clear_buffer(&self.sums, 0, None);
        {
            let mut p = encoder.begin_compute_pass(&Default::default());
            p.set_pipeline(&self.pipelines[0]);
            p.set_bind_group(0, &self.bind, &[]);
            p.dispatch_workgroups(sim.count().div_ceil(64), 1, 1);
            p.set_pipeline(&self.pipelines[1]);
            p.dispatch_workgroups(1, 1, 1);
        }
        encoder.copy_buffer_to_buffer(&self.sums, 0, &self.staging, 0, SUMS);
        encoder.copy_buffer_to_buffer(&sim.solid_buf, 0, &self.staging, SUMS, BODIES);
        self.count.store(sim.count(), Ordering::Release);
        self.marks[0].store(sim.edits, Ordering::Release);
        self.marks[1].store(sim.epoch, Ordering::Release);
        self.state.store(COPIED, Ordering::Release);
    }

    /// Call after submitting. Returns totals when a count has arrived.
    pub fn poll(&self) -> Option<Totals> {
        match self.state.load(Ordering::Acquire) {
            COPIED => {
                self.state.store(WAITING, Ordering::Release);
                let state = self.state.clone();
                self.staging.slice(..).map_async(wgpu::MapMode::Read, move |r| {
                    state.store(if r.is_ok() { READY } else { IDLE }, Ordering::Release);
                });
                None
            }
            READY => {
                let out = {
                    let view = self.staging.slice(..).get_mapped_range().ok()?;
                    let s: Vec<i32> = bytemuck::pod_collect_to_vec(&view[..SUMS as usize]);
                    let end = view.len() - size_of::<Pick>();
                    let b: Vec<Body> = bytemuck::pod_collect_to_vec(&view[SUMS as usize..end]);
                    let mut t = read(&s, &b, self.count.load(Ordering::Acquire));
                    t.pick = bytemuck::pod_read_unaligned(&view[end..]);
                    t.edits = self.marks[0].load(Ordering::Acquire);
                    t.epoch = self.marks[1].load(Ordering::Acquire);
                    t
                };
                self.staging.unmap();
                self.state.store(IDLE, Ordering::Release);
                Some(out)
            }
            _ => None,
        }
    }
}

/// Speeds counted in tally.wgsl.
const MARKS: [f32; 6] = [1.0, 1.5, 2.2, 3.0, 4.0, 5.0];

fn read(s: &[i32], b: &[Body], count: u32) -> Totals {
    let mass = |i: usize| s[i] as f32 / 512.0;
    let heat = |i: usize| s[i] as f32 / 16.0;
    let mut t = Totals {
        water: mass(0),
        ice: mass(1),
        sand: mass(2),
        jelly: mass(3),
        oil: mass(4),
        honey: mass(5),
        lava: mass(6),
        rock: mass(7),
        steam: mass(8),
        gone: s[9] as u32,
        snaps: s[22] as u32,
        count,
        warm_water: heat(16),
        melting: heat(17),
        cold_ice: heat(18),
        steaming: s[19] as f32 / 2.0,
        other: heat(20) + s[21] as f32 / 2.0,
        probes: std::array::from_fn(|k| {
            let f = |j: usize| f32::from_bits(s[32 + 4 * k + j] as u32);
            ProbeReading { temp: f(0), pressure: f(1), speed: f(2), level: f(3) }
        }),
        speed: (0..6)
            .find(|&i| s[10 + i] as f32 <= count as f32 * 1e-3)
            .map_or(f32::INFINITY, |i| MARKS[i]),
        bodies: vec![BodyReading::default(); b.len()],
        raw: b.to_vec(),
        ..Default::default()
    };
    for (r, b) in t.bodies.iter_mut().zip(b) {
        if b.shape != 0 {
            *r = BodyReading {
                present: true,
                conducts: b.exchange > 0.0,
                temp: b.temp,
                heat: b.heat_cap * b.temp + b.purse,
                pos: b.pos,
                speed: b.vel.iter().map(|v| v * v).sum::<f32>().sqrt(),
            };
        }
    }
    t
}
