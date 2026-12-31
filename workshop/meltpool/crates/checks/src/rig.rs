//! Runs a scene without a window and reads the results back.

use meltpool::{Body, Bond, Grain, Particle, Scene, Shop, Sim, Tally, MAX_BODIES, MAX_GRAINS};

pub struct Rig {
    pub device: wgpu::Device,
    pub queue: wgpu::Queue,
    pub shop: Shop,
    pub sim: Sim,
    tally: Option<Tally>,
}

pub fn gpu() -> (wgpu::Device, wgpu::Queue) {
    let instance = wgpu::Instance::new(wgpu::InstanceDescriptor::new_without_display_handle());
    let adapter =
        pollster::block_on(instance.request_adapter(&wgpu::RequestAdapterOptions::default()))
            .expect("no GPU found");
    let limits = wgpu::Limits {
        max_storage_buffer_binding_size: adapter.limits().max_storage_buffer_binding_size,
        max_buffer_size: adapter.limits().max_buffer_size,
        ..Default::default()
    };
    pollster::block_on(adapter.request_device(&wgpu::DeviceDescriptor {
        required_features: adapter.features() & wgpu::Features::TIMESTAMP_QUERY,
        required_limits: limits,
        ..Default::default()
    }))
    .expect("no GPU device")
}

impl Rig {
    pub fn new(scene: &Scene) -> Self {
        let (device, queue) = gpu();
        let shop = Shop::new(&device);
        let sim = Sim::new(&shop, scene);
        Self { device, queue, shop, sim, tally: None }
    }

    /// The same, but imitating hardware that rounds small numbers down.
    pub fn rough(scene: &Scene) -> Self {
        let (device, queue) = gpu();
        let shop = Shop::rough(&device);
        let sim = Sim::new(&shop, scene);
        Self { device, queue, shop, sim, tally: None }
    }

    /// Lets a calm pool get by with fewer steps, as the page does.
    pub fn thrifty(mut self) -> Self {
        self.tally = Some(Tally::new(&self.shop, &self.sim));
        self
    }

    pub fn advance(&mut self, seconds: f32) {
        let n = self.sim.substeps_for(seconds);
        let mut e = self.device.create_command_encoder(&Default::default());
        self.sim.advance(&self.queue, &mut e, seconds, n);
        if let Some(t) = &self.tally {
            t.encode(&mut e, &self.sim);
        }
        self.queue.submit([e.finish()]);
        if let Some(t) = &self.tally {
            let _ = self.device.poll(wgpu::PollType::Poll);
            if let Some(totals) = t.poll() {
                self.sim.heed(&totals);
            }
        }
    }

    /// One 60 Hz frame.
    pub fn frame(&mut self) {
        self.advance(1.0 / 60.0);
    }

    pub fn fetch(&self, src: &wgpu::Buffer, size: u64) -> Vec<u8> {
        let to = self.device.create_buffer(&wgpu::BufferDescriptor {
            label: None,
            size,
            usage: wgpu::BufferUsages::MAP_READ | wgpu::BufferUsages::COPY_DST,
            mapped_at_creation: false,
        });
        let mut e = self.device.create_command_encoder(&Default::default());
        e.copy_buffer_to_buffer(src, 0, &to, 0, size);
        self.queue.submit([e.finish()]);
        to.slice(..).map_async(wgpu::MapMode::Read, |r| r.unwrap());
        self.device.poll(wgpu::PollType::wait_indefinitely()).unwrap();
        let v = to.slice(..).get_mapped_range().unwrap().to_vec();
        v
    }

    pub fn grains(&self) -> Vec<Grain> {
        let b = self.fetch(self.sim.grain_buffer(), (MAX_GRAINS * size_of::<Grain>()) as u64);
        bytemuck::pod_collect_to_vec(&b)
    }

    pub fn bonds(&self) -> Vec<Bond> {
        let n = self.sim.params.bond_count as u64 * size_of::<Bond>() as u64;
        if n == 0 {
            return Vec::new();
        }
        bytemuck::pod_collect_to_vec(&self.fetch(self.sim.bond_buffer(), n))
    }

    pub fn bodies(&self) -> Vec<Body> {
        let b = self.fetch(self.sim.body_buffer(), (MAX_BODIES * size_of::<Body>()) as u64);
        bytemuck::pod_collect_to_vec(&b)
    }

    pub fn read(&self) -> (Vec<Particle>, Vec<Body>) {
        let n = self.sim.count() as u64 * size_of::<Particle>() as u64;
        let p = self.fetch(self.sim.particle_buffer(), n);
        let b = self.fetch(self.sim.body_buffer(), (MAX_BODIES * size_of::<Body>()) as u64);
        (bytemuck::pod_collect_to_vec(&p), bytemuck::pod_collect_to_vec(&b))
    }
}

/// Draws one frame off screen and returns RGBA bytes.
pub fn snapshot(
    rig: &Rig,
    view: &mut meltpool::View,
    cam: &meltpool::Camera,
    w: u32,
    h: u32,
) -> Vec<u8> {
    let t = rig.device.create_texture(&wgpu::TextureDescriptor {
        label: None,
        size: wgpu::Extent3d { width: w, height: h, depth_or_array_layers: 1 },
        mip_level_count: 1,
        sample_count: 1,
        dimension: wgpu::TextureDimension::D2,
        format: wgpu::TextureFormat::Rgba8Unorm,
        usage: wgpu::TextureUsages::RENDER_ATTACHMENT | wgpu::TextureUsages::COPY_SRC,
        view_formats: &[],
    });
    let mut e = rig.device.create_command_encoder(&Default::default());
    view.draw(
        &rig.shop,
        &rig.queue,
        &mut e,
        &rig.sim,
        cam,
        &t.create_view(&Default::default()),
        [w, h],
    );
    let row = (w * 4).next_multiple_of(256);
    let to = rig.device.create_buffer(&wgpu::BufferDescriptor {
        label: None,
        size: (row * h) as u64,
        usage: wgpu::BufferUsages::MAP_READ | wgpu::BufferUsages::COPY_DST,
        mapped_at_creation: false,
    });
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
        wgpu::Extent3d { width: w, height: h, depth_or_array_layers: 1 },
    );
    rig.queue.submit([e.finish()]);
    to.slice(..).map_async(wgpu::MapMode::Read, |r| r.unwrap());
    rig.device.poll(wgpu::PollType::wait_indefinitely()).unwrap();
    let data = to.slice(..).get_mapped_range().unwrap();
    data.chunks(row as usize).flat_map(|r| r[..(w * 4) as usize].to_vec()).collect()
}
