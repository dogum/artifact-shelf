//! Asks the GPU how long each stage took.

use std::sync::atomic::{AtomicU32, Ordering};
use std::sync::Arc;

const PAIRS: u32 = 96;
const BYTES: u64 = PAIRS as u64 * 16;

const IDLE: u32 = 0;
const COPIED: u32 = 1;
const WAITING: u32 = 2;
const READY: u32 = 3;

/// Hands out places to write start and end times, one pair per stage.
pub struct Stopwatch {
    set: wgpu::QuerySet,
    resolve: wgpu::Buffer,
    staging: wgpu::Buffer,
    /// Nanoseconds per tick.
    period: f32,
    names: Vec<&'static str>,
    pending: Vec<&'static str>,
    state: Arc<AtomicU32>,
    on: bool,
}

impl Stopwatch {
    /// Nothing if the device was opened without `TIMESTAMP_QUERY`.
    pub fn new(device: &wgpu::Device, queue: &wgpu::Queue) -> Option<Self> {
        if !device.features().contains(wgpu::Features::TIMESTAMP_QUERY) {
            return None;
        }
        use wgpu::BufferUsages as U;
        let buffer = |label, usage| {
            device.create_buffer(&wgpu::BufferDescriptor {
                label: Some(label),
                size: BYTES,
                usage,
                mapped_at_creation: false,
            })
        };
        Some(Self {
            set: device.create_query_set(&wgpu::QuerySetDescriptor {
                label: Some("stopwatch"),
                ty: wgpu::QueryType::Timestamp,
                count: PAIRS * 2,
            }),
            resolve: buffer("times", U::QUERY_RESOLVE | U::COPY_SRC),
            staging: buffer("times readback", U::MAP_READ | U::COPY_DST),
            period: queue.get_timestamp_period(),
            names: Vec::new(),
            pending: Vec::new(),
            state: Arc::new(AtomicU32::new(IDLE)),
            on: false,
        })
    }

    /// Call before recording a frame. The frame is timed only if the last
    /// one's times have come back.
    pub fn begin(&mut self) {
        self.on = self.state.load(Ordering::Acquire) == IDLE;
        self.names.clear();
    }

    /// Where a stage should write its times, if this frame is being timed.
    pub fn lap(&mut self, name: &'static str) -> Option<(wgpu::QuerySet, u32)> {
        if !self.on || self.names.len() as u32 >= PAIRS {
            return None;
        }
        self.names.push(name);
        Some((self.set.clone(), 2 * (self.names.len() as u32 - 1)))
    }

    /// Call after recording a frame.
    pub fn end(&mut self, encoder: &mut wgpu::CommandEncoder) {
        if !self.on || self.names.is_empty() {
            return;
        }
        let n = self.names.len() as u32;
        encoder.resolve_query_set(&self.set, 0..2 * n, &self.resolve, 0);
        encoder.copy_buffer_to_buffer(&self.resolve, 0, &self.staging, 0, BYTES);
        self.pending = std::mem::take(&mut self.names);
        self.state.store(COPIED, Ordering::Release);
    }

    /// Call after submitting. Milliseconds per stage, added up over repeats,
    /// when a timed frame has come back.
    pub fn poll(&mut self) -> Option<Vec<(&'static str, f32)>> {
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
                let ticks: Vec<u64> = {
                    let view = self.staging.slice(..).get_mapped_range().ok()?;
                    bytemuck::pod_collect_to_vec(&view[..])
                };
                self.staging.unmap();
                self.state.store(IDLE, Ordering::Release);
                let mut out: Vec<(&'static str, f32)> = Vec::new();
                for (i, name) in self.pending.iter().enumerate() {
                    let ns = ticks[2 * i + 1].saturating_sub(ticks[2 * i]) as f32 * self.period;
                    match out.iter_mut().find(|e| e.0 == *name) {
                        Some(e) => e.1 += ns / 1e6,
                        None => out.push((name, ns / 1e6)),
                    }
                }
                Some(out)
            }
            _ => None,
        }
    }
}
