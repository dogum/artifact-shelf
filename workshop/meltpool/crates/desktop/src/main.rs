//! The same engine in a native window: Metal on a Mac, Vulkan or DX12
//! elsewhere.
//!
//!     cargo run --release -p meltpool-desktop -- [scene] [cell size in metres]
//!
//! Drag in the pool to push or grab. Hold H to heat or F to freeze while
//! dragging. Drag outside the pool to turn, scroll to zoom. 1 to 4 pick a
//! scene, R starts it again, B drops a hot ball, space pauses.

use meltpool::{scenes, Camera, Shop, Sim, Solid, Tally, Tool, View};
use std::sync::Arc;
use std::time::Instant;
use winit::application::ApplicationHandler;
use winit::dpi::LogicalSize;
use winit::event::{ElementState, MouseButton, MouseScrollDelta, WindowEvent};
use winit::event_loop::{ActiveEventLoop, EventLoop};
use winit::keyboard::{Key, NamedKey};
use winit::window::{Window, WindowId};

struct Gpu {
    window: Arc<Window>,
    surface: wgpu::Surface<'static>,
    device: wgpu::Device,
    queue: wgpu::Queue,
    config: wgpu::SurfaceConfiguration,
    shop: Shop,
    sim: Sim,
    tally: Tally,
    view: View,
    camera: Camera,
    last: Instant,
}

#[derive(Default)]
struct App {
    gpu: Option<Gpu>,
    scene: String,
    h: f32,
    cursor: [f32; 2],
    tool_down: bool,
    turning: bool,
    tool: Option<Tool>,
    last_ray: Option<([f32; 3], Instant)>,
    paused: bool,
}

impl Gpu {
    fn new(window: Arc<Window>, scene: &str, h: f32) -> Self {
        let instance = wgpu::Instance::new(wgpu::InstanceDescriptor::new_without_display_handle());
        let surface = instance.create_surface(window.clone()).expect("no surface");
        let adapter = pollster::block_on(instance.request_adapter(&wgpu::RequestAdapterOptions {
            power_preference: wgpu::PowerPreference::HighPerformance,
            compatible_surface: Some(&surface),
            ..Default::default()
        }))
        .expect("no GPU found");
        println!("running on {} ({:?})", adapter.get_info().name, adapter.get_info().backend);
        let (device, queue) = pollster::block_on(adapter.request_device(&wgpu::DeviceDescriptor {
            // The finest grids need bigger buffers than the default.
            required_limits: wgpu::Limits {
                max_storage_buffer_binding_size: adapter.limits().max_storage_buffer_binding_size,
                max_buffer_size: adapter.limits().max_buffer_size,
                ..Default::default()
            },
            ..Default::default()
        }))
        .expect("no GPU device");
        let size = window.inner_size();
        let mut config = surface
            .get_default_config(&adapter, size.width.max(1), size.height.max(1))
            .expect("this GPU cannot draw to the window");
        config.format = config.format.remove_srgb_suffix();
        config.view_formats = vec![];
        surface.configure(&device, &config);
        let s = scenes::by_name(scene, h).expect("unknown scene");
        let shop = Shop::new(&device);
        let sim = Sim::new(&shop, &s);
        let tally = Tally::new(&shop, &sim);
        let view = View::new(&shop, &sim, config.format);
        let camera = scenes::camera(&s);
        Self {
            window,
            surface,
            device,
            queue,
            config,
            shop,
            sim,
            tally,
            view,
            camera,
            last: Instant::now(),
        }
    }

    fn load(&mut self, scene: &str, h: f32) {
        let s = scenes::by_name(scene, h).expect("unknown scene");
        self.sim = Sim::new(&self.shop, &s);
        self.tally = Tally::new(&self.shop, &self.sim);
        self.view = View::new(&self.shop, &self.sim, self.config.format);
    }

    fn aspect(&self) -> f32 {
        self.config.width as f32 / self.config.height as f32
    }

    fn draw(&mut self, paused: bool) {
        let gone = self.last.elapsed().as_secs_f32().min(1.0 / 30.0);
        self.last = Instant::now();
        // Calm water needs fewer steps.
        if let Some(t) = self.tally.poll() {
            self.sim.heed(&t);
        }
        let mut e = self.device.create_command_encoder(&Default::default());
        if !paused && gone > 0.0 {
            let n = self.sim.substeps_for(gone);
            self.sim.advance(&self.queue, &mut e, gone, n);
            self.tally.encode(&mut e, &self.sim);
        }
        use wgpu::CurrentSurfaceTexture as T;
        match self.surface.get_current_texture() {
            T::Success(t) | T::Suboptimal(t) => {
                let target = t.texture.create_view(&Default::default());
                let size = [self.config.width, self.config.height];
                self.view.draw(
                    &self.shop,
                    &self.queue,
                    &mut e,
                    &self.sim,
                    &self.camera,
                    &target,
                    size,
                );
                self.queue.submit([e.finish()]);
                self.queue.present(t);
            }
            _ => {
                self.queue.submit([e.finish()]);
                self.surface.configure(&self.device, &self.config);
            }
        }
    }
}

impl App {
    fn press(&mut self, start: bool) {
        let tool = self.tool.unwrap_or(Tool::Push);
        let Some(g) = &mut self.gpu else { return };
        let (ro, rd) = g.camera.ray(self.cursor[0], self.cursor[1], g.aspect());
        let now = Instant::now();
        let turn = match self.last_ray {
            Some((old, when)) if !start => {
                let dt = (now - when).as_secs_f32().max(0.004);
                std::array::from_fn(|k| ((rd[k] - old[k]) / dt).clamp(-3.0, 3.0))
            }
            _ => [0.0; 3],
        };
        self.last_ray = Some((rd, now));
        g.sim.press(tool, ro, rd, turn, start);
    }

    fn key(&mut self, key: Key, down: bool) {
        let Some(g) = &mut self.gpu else { return };
        match key.as_ref() {
            Key::Character("h") => self.tool = down.then_some(Tool::Heat),
            Key::Character("f") => self.tool = down.then_some(Tool::Freeze),
            Key::Named(NamedKey::Space) if down => self.paused = !self.paused,
            Key::Character("r") if down => g.load(&self.scene, self.h),
            Key::Character("b") if down => {
                let [w, h, d] = g.sim.scene().size();
                let ball = Solid::steel_ball(0.2, [w * 0.5, h - 0.4, d * 0.5], 1050.0);
                g.sim.add_solid(&g.queue, &ball);
            }
            Key::Character(c) if down => {
                if let Some(name) =
                    c.parse::<usize>().ok().and_then(|n| scenes::NAMES.get(n.wrapping_sub(1)))
                {
                    self.scene = name.to_string();
                    g.load(&self.scene, self.h);
                }
            }
            _ => {}
        }
    }
}

impl ApplicationHandler for App {
    fn resumed(&mut self, el: &ActiveEventLoop) {
        if self.gpu.is_none() {
            let look = Window::default_attributes()
                .with_title("Meltpool")
                .with_inner_size(LogicalSize::new(1100.0, 700.0));
            let window = Arc::new(el.create_window(look).expect("no window"));
            self.gpu = Some(Gpu::new(window, &self.scene, self.h));
        }
    }

    fn window_event(&mut self, el: &ActiveEventLoop, _: WindowId, event: WindowEvent) {
        match event {
            WindowEvent::CloseRequested => el.exit(),
            WindowEvent::Resized(size) => {
                if let Some(g) = &mut self.gpu {
                    g.config.width = size.width.max(1);
                    g.config.height = size.height.max(1);
                    g.surface.configure(&g.device, &g.config);
                }
            }
            WindowEvent::RedrawRequested => {
                if self.tool_down {
                    self.press(false);
                }
                let paused = self.paused;
                if let Some(g) = &mut self.gpu {
                    g.draw(paused);
                    g.window.request_redraw();
                }
            }
            WindowEvent::CursorMoved { position, .. } => {
                let Some(g) = &mut self.gpu else { return };
                let (w, h) = (g.config.width as f32, g.config.height as f32);
                let at = [position.x as f32 / w * 2.0 - 1.0, 1.0 - position.y as f32 / h * 2.0];
                if self.turning {
                    g.camera.yaw -= (at[0] - self.cursor[0]) * 1.6;
                    let p = g.camera.pitch - (at[1] - self.cursor[1]) * 1.2;
                    g.camera.pitch = p.clamp(-0.12, 1.35);
                }
                self.cursor = at;
            }
            WindowEvent::MouseInput { state, button, .. } => {
                let down = state == ElementState::Pressed;
                let over = self.gpu.as_ref().is_some_and(|g| {
                    let (ro, rd) = g.camera.ray(self.cursor[0], self.cursor[1], g.aspect());
                    g.sim.scene().hit_by(ro, rd, g.view.rim + 0.7)
                });
                if down && button == MouseButton::Left && over {
                    self.tool_down = true;
                    self.press(true);
                } else if down {
                    self.turning = true;
                } else {
                    self.tool_down = false;
                    self.turning = false;
                    self.last_ray = None;
                    if let Some(g) = &mut self.gpu {
                        g.sim.release();
                    }
                }
            }
            WindowEvent::MouseWheel { delta, .. } => {
                let y = match delta {
                    MouseScrollDelta::LineDelta(_, y) => y * 0.08,
                    MouseScrollDelta::PixelDelta(p) => p.y as f32 * 0.002,
                };
                if let Some(g) = &mut self.gpu {
                    g.camera.distance = (g.camera.distance * (-y).exp()).clamp(2.6, 14.0);
                }
            }
            WindowEvent::KeyboardInput { event, .. } => {
                self.key(event.logical_key, event.state == ElementState::Pressed)
            }
            _ => {}
        }
    }
}

fn main() {
    let mut args = std::env::args().skip(1);
    let mut app = App {
        scene: args.next().unwrap_or_else(|| "quench".into()),
        h: args.next().and_then(|x| x.parse().ok()).unwrap_or(0.05),
        ..Default::default()
    };
    if !scenes::NAMES.contains(&app.scene.as_str()) {
        eprintln!("scenes: {}", scenes::NAMES.join(", "));
        std::process::exit(2);
    }
    EventLoop::new().expect("no display").run_app(&mut app).expect("window failed");
}
