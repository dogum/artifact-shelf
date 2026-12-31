//! Draws a running simulation.

use crate::camera::{Camera, V3};
use crate::shop::Shop;
use crate::sim::{Sim, BLOCKS};
use crate::stopwatch::Stopwatch;
use bytemuck::{bytes_of, Pod, Zeroable};
use wgpu::TextureViewDimension::{D2, D3};

/// Pixels of the light map: the pool floor on top, and under it four smaller
/// pictures of the same light on its way down.
const FLOOR: [u32; 2] = [1024, 576];
const NET: [u32; 2] = [336, 192];
const HDR: wgpu::TextureFormat = wgpu::TextureFormat::Rgba16Float;
const BLOOMS: u32 = 6;
/// Points on the ripple sheet, and how many loose bits can be drawn.
const SHEET: [u32; 2] = [512, 288];
const BITS: u64 = 24_000;

#[derive(Clone, Copy, Pod, Zeroable)]
#[repr(C)]
struct Eye {
    pos: V3,
    aspect: f32,
    right: V3,
    zoom: f32,
    up: V3,
    time: f32,
    ahead: V3,
    rim: f32,
    was_pos: V3,
    lift: f32,
    was_right: V3,
    frame: u32,
    was_up: V3,
    sharp: f32,
    was_ahead: V3,
    was_lift: f32,
    small: [f32; 2],
    full: [f32; 2],
    jitter: [f32; 2],
    lamp: f32,
    still: f32,
}

/// Something a shader can be given.
#[derive(Clone)]
enum Give<'a> {
    Uniform(&'a wgpu::Buffer),
    Read(&'a wgpu::Buffer),
    Write(&'a wgpu::Buffer),
    Tex(&'a wgpu::TextureView, wgpu::TextureViewDimension),
    Store(&'a wgpu::TextureView, wgpu::TextureViewDimension),
    Smooth(&'a wgpu::Sampler),
}

/// Bundles resources for a shader, and makes the layout they follow known
/// under the same name.
fn bind(
    shop: &Shop,
    label: &str,
    stages: wgpu::ShaderStages,
    list: &[(u32, Give)],
) -> wgpu::BindGroup {
    let buffer =
        |ty| wgpu::BindingType::Buffer { ty, has_dynamic_offset: false, min_binding_size: None };
    let layout = shop.layout(
        label,
        &list
            .iter()
            .map(|(binding, give)| wgpu::BindGroupLayoutEntry {
                binding: *binding,
                visibility: stages,
                ty: match give {
                    Give::Uniform(_) => buffer(wgpu::BufferBindingType::Uniform),
                    Give::Read(_) => buffer(wgpu::BufferBindingType::Storage { read_only: true }),
                    Give::Write(_) => buffer(wgpu::BufferBindingType::Storage { read_only: false }),
                    Give::Tex(_, dim) => wgpu::BindingType::Texture {
                        sample_type: wgpu::TextureSampleType::Float { filterable: true },
                        view_dimension: *dim,
                        multisampled: false,
                    },
                    Give::Store(_, dim) => wgpu::BindingType::StorageTexture {
                        access: wgpu::StorageTextureAccess::WriteOnly,
                        format: HDR,
                        view_dimension: *dim,
                    },
                    Give::Smooth(_) => {
                        wgpu::BindingType::Sampler(wgpu::SamplerBindingType::Filtering)
                    }
                },
                count: None,
            })
            .collect::<Vec<_>>(),
    );
    shop.device.create_bind_group(&wgpu::BindGroupDescriptor {
        label: Some(label),
        layout: &layout,
        entries: &list
            .iter()
            .map(|(binding, give)| wgpu::BindGroupEntry {
                binding: *binding,
                resource: match give {
                    Give::Uniform(b) | Give::Read(b) | Give::Write(b) => b.as_entire_binding(),
                    Give::Tex(t, _) | Give::Store(t, _) => wgpu::BindingResource::TextureView(t),
                    Give::Smooth(s) => wgpu::BindingResource::Sampler(s),
                },
            })
            .collect::<Vec<_>>(),
    })
}

/// Everything that depends on the size of the picture.
struct Screen {
    size: [u32; 2],
    textures: Vec<wgpu::Texture>,
    trace: [wgpu::BindGroup; 2],
    resolve: [wgpu::BindGroup; 2],
    shrink: [Vec<wgpu::BindGroup>; 2],
    grow: Vec<wgpu::BindGroup>,
    finish: [wgpu::BindGroup; 2],
    bits: [wgpu::BindGroup; 2],
}

impl Drop for Screen {
    fn drop(&mut self) {
        self.textures.iter().for_each(wgpu::Texture::destroy);
    }
}

struct Pipes {
    trace: wgpu::ComputePipeline,
    resolve: wgpu::ComputePipeline,
    shrink: wgpu::ComputePipeline,
    grow: wgpu::ComputePipeline,
    finish: wgpu::RenderPipeline,
    bits: wgpu::RenderPipeline,
}

pub struct View {
    eye_buf: wgpu::Buffer,
    sampler: wgpu::Sampler,
    format: wgpu::TextureFormat,
    fine: [u32; 3],
    cells: [u32; 3],
    splat: (wgpu::ComputePipeline, wgpu::BindGroup),
    lift: (wgpu::ComputePipeline, wgpu::BindGroup),
    blur: (wgpu::ComputePipeline, wgpu::BindGroup),
    /// One of each for even and odd frames, which swap past and present.
    shape: (wgpu::ComputePipeline, [wgpu::BindGroup; 2]),
    marks: ([wgpu::ComputePipeline; 4], [wgpu::BindGroup; 2]),
    extras: ([wgpu::ComputePipeline; 3], wgpu::BindGroup),
    /// The same for oil, honey, lava and rock, when there are any.
    more: Option<([wgpu::ComputePipeline; 2], [wgpu::BindGroup; 2])>,
    others: [wgpu::TextureView; 2],
    airs: wgpu::TextureView,
    shine: wgpu::TextureView,
    knit: (wgpu::ComputePipeline, [wgpu::BindGroup; 2]),
    beams: (wgpu::RenderPipeline, wgpu::BindGroup),
    crests: (wgpu::ComputePipeline, wgpu::BindGroup),
    ripple: ([wgpu::ComputePipeline; 2], [wgpu::BindGroup; 2]),
    loose: ([wgpu::ComputePipeline; 3], [wgpu::BindGroup; 2]),
    ripple_tex: wgpu::TextureView,
    bits: wgpu::Buffer,
    todo: wgpu::Buffer,
    bits_module: wgpu::ShaderModule,
    net: wgpu::Buffer,
    floor: wgpu::TextureView,
    shapes: [wgpu::TextureView; 2],
    extras_tex: wgpu::TextureView,
    bricks: wgpu::Buffer,
    trace_module: wgpu::ShaderModule,
    post_module: wgpu::ShaderModule,
    pipes: Option<Pipes>,
    screen: Option<Screen>,
    frame: u32,
    was: Option<(V3, V3, V3, V3, f32)>,
    /// Height of the pool edge, metres above the tank floor.
    pub rim: f32,
    /// How bright the lamps are: 1 by day, 0 for night.
    pub lamp: f32,
    /// Side of the traced picture as a share of the final one. The rest is
    /// filled in over a few frames.
    pub scale: f32,
    owned_buffers: Vec<wgpu::Buffer>,
    owned_textures: Vec<wgpu::Texture>,
}

impl Drop for View {
    fn drop(&mut self) {
        self.owned_buffers.iter().for_each(wgpu::Buffer::destroy);
        self.owned_textures.iter().for_each(wgpu::Texture::destroy);
    }
}

fn halton(mut i: u32, base: u32) -> f32 {
    let (mut f, mut r) = (1.0, 0.0);
    while i > 0 {
        f /= base as f32;
        r += f * (i % base) as f32;
        i /= base;
    }
    r
}

fn texture(
    device: &wgpu::Device,
    label: &str,
    size: [u32; 3],
    mips: u32,
    dimension: wgpu::TextureDimension,
    usage: wgpu::TextureUsages,
) -> wgpu::Texture {
    device.create_texture(&wgpu::TextureDescriptor {
        label: Some(label),
        size: wgpu::Extent3d { width: size[0], height: size[1], depth_or_array_layers: size[2] },
        mip_level_count: mips,
        sample_count: 1,
        dimension,
        format: HDR,
        usage,
        view_formats: &[],
    })
}

impl View {
    pub fn new(shop: &Shop, sim: &Sim, format: wgpu::TextureFormat) -> Self {
        let device = &shop.device;
        use wgpu::BufferUsages as U;
        use wgpu::TextureUsages as T;
        let cells = sim.params.n;
        let fine = cells.map(|x| x * 2);
        let voxels: u64 = fine.iter().map(|&x| x as u64).product();
        let brick_count: u64 = cells.iter().map(|&x| x.div_ceil(2) as u64).product();
        let buffer = |label, size, usage| {
            device.create_buffer(&wgpu::BufferDescriptor {
                label: Some(label),
                size,
                usage,
                mapped_at_creation: false,
            })
        };
        let eye_buf = buffer("eye", size_of::<Eye>() as u64, U::UNIFORM | U::COPY_DST);
        let ink = buffer("ink", voxels * 8, U::STORAGE);
        let bricks = buffer("bricks", brick_count * 8, U::STORAGE);
        // The net of light rays, as triangles over a shared grid of corners.
        let mut index = Vec::with_capacity((NET[0] * NET[1] * 6) as usize);
        let across = NET[0] + 1;
        for y in 0..NET[1] {
            for x in 0..NET[0] {
                let a = x + y * across;
                index.extend([a, a + 1, a + across, a + 1, a + across + 1, a + across]);
            }
        }
        let net = {
            use wgpu::util::DeviceExt;
            device.create_buffer_init(&wgpu::util::BufferInitDescriptor {
                label: Some("light net"),
                contents: bytemuck::cast_slice(&index),
                usage: U::INDEX,
            })
        };

        let mut owned_textures = Vec::new();
        let mut volume = |label, size| {
            let t = texture(
                device,
                label,
                size,
                1,
                wgpu::TextureDimension::D3,
                T::STORAGE_BINDING | T::TEXTURE_BINDING,
            );
            let v = t.create_view(&Default::default());
            owned_textures.push(t);
            v
        };
        let rough = volume("rough", fine);
        let softer = volume("softer", fine);
        let shapes = [volume("shapes 0", fine), volume("shapes 1", fine)];
        let extras_tex = volume("extras", cells);
        let airs = volume("airs", cells);
        let lumps = cells.map(|x| x.div_ceil(8));
        let shine = volume("shine", lumps);
        // Oil, honey, lava and rock have a texture of their own, but only when
        // they are there.
        let syrup = sim.params.syrup == 1;
        let others = ["others 0", "others 1"].map(|l| volume(l, if syrup { fine } else { [1; 3] }));
        let embers = buffer("embers", lumps.iter().product::<u32>() as u64 * 16, U::STORAGE);
        let floor = {
            let t = texture(
                device,
                "floor light",
                [FLOOR[0], 2 * FLOOR[1], 1],
                1,
                wgpu::TextureDimension::D2,
                T::RENDER_ATTACHMENT | T::TEXTURE_BINDING,
            );
            let v = t.create_view(&Default::default());
            owned_textures.push(t);
            v
        };
        let sheets = ["ripples 0", "ripples 1"].map(|label| {
            let t = texture(
                device,
                label,
                [SHEET[0], SHEET[1], 1],
                1,
                wgpu::TextureDimension::D2,
                T::STORAGE_BINDING | T::TEXTURE_BINDING,
            );
            let v = t.create_view(&Default::default());
            owned_textures.push(t);
            v
        });
        let crest = buffer("crests", (cells[0] * cells[2]) as u64 * 16, U::STORAGE);
        let taps = buffer("taps", (SHEET[0] * SHEET[1]) as u64 * 4, U::STORAGE);
        let bits = buffer("loose bits", BITS * 32, U::STORAGE);
        let todo = buffer("loose count", 32, U::STORAGE | U::INDIRECT);
        let sampler = device.create_sampler(&wgpu::SamplerDescriptor {
            mag_filter: wgpu::FilterMode::Linear,
            min_filter: wgpu::FilterMode::Linear,
            ..Default::default()
        });

        let field = shop.module("field", &[BLOCKS, include_str!("shaders/field.wgsl")]);
        let c = wgpu::ShaderStages::COMPUTE;
        let params = &sim.params_buf;
        let splat = bind(
            shop,
            "splat",
            c,
            &[
                (0, Give::Uniform(params)),
                (1, Give::Write(&sim.particle_buf)),
                (3, Give::Write(&sim.grid_buf)),
                (4, Give::Write(&sim.solid_buf)),
                (9, Give::Write(&sim.bin_buf)),
                (10, Give::Write(&sim.order_buf)),
                (13, Give::Write(&ink)),
            ],
        );
        let lift = bind(
            shop,
            "lift",
            c,
            &[(0, Give::Uniform(params)), (13, Give::Write(&ink)), (19, Give::Store(&rough, D3))],
        );
        let blur = bind(
            shop,
            "blur",
            c,
            &[
                (0, Give::Uniform(params)),
                (16, Give::Tex(&rough, D3)),
                (18, Give::Smooth(&sampler)),
                (19, Give::Store(&softer, D3)),
            ],
        );
        let shape = [0, 1].map(|k| {
            bind(
                shop,
                "shape",
                c,
                &[
                    (0, Give::Uniform(params)),
                    (3, Give::Write(&sim.grid_buf)),
                    (4, Give::Write(&sim.solid_buf)),
                    (5, Give::Write(&sim.grain_buf)),
                    (6, Give::Write(&sim.bond_buf)),
                    (14, Give::Write(&sim.facet_buf)),
                    (16, Give::Tex(&softer, D3)),
                    (17, Give::Tex(&shapes[1 - k], D3)),
                    (18, Give::Smooth(&sampler)),
                    (19, Give::Store(&shapes[k], D3)),
                ],
            )
        });
        let marks = [0, 1].map(|k| {
            bind(
                shop,
                "bricks",
                c,
                &[
                    (0, Give::Uniform(params)),
                    (15, Give::Write(&bricks)),
                    (16, Give::Tex(&shapes[k], D3)),
                    (17, Give::Tex(&others[k], D3)),
                ],
            )
        });
        let extras_module = shop.module("extras", &[include_str!("shaders/extras.wgsl")]);
        let extras = bind(
            shop,
            "extras",
            c,
            &[
                (0, Give::Uniform(params)),
                (3, Give::Read(&sim.grid_buf)),
                (4, Give::Write(&embers)),
                (19, Give::Store(&extras_tex, D3)),
                (20, Give::Store(&airs, D3)),
                (21, Give::Store(&shine, D3)),
            ],
        );
        let more = syrup.then(|| {
            [0, 1].map(|k| {
                bind(
                    shop,
                    "shape more",
                    c,
                    &[
                        (0, Give::Uniform(params)),
                        (3, Give::Write(&sim.grid_buf)),
                        (16, Give::Tex(&softer, D3)),
                        (17, Give::Tex(&others[1 - k], D3)),
                        (18, Give::Smooth(&sampler)),
                        (19, Give::Store(&others[k], D3)),
                    ],
                )
            })
        });
        let ripple_module = shop.module("ripples", &[include_str!("shaders/ripple.wgsl")]);
        let ripple_list = |k: usize| {
            [
                (0, Give::Uniform(params)),
                (3, Give::Read(&sim.grid_buf)),
                (20, Give::Write(&crest)),
                (21, Give::Write(&taps)),
                (22, Give::Tex(&sheets[k], D2)),
                (23, Give::Store(&sheets[1 - k], D2)),
            ]
        };
        let ripple = [0, 1].map(|k| bind(shop, "ripples", c, &ripple_list(k)));
        let loose_module = shop.module("loose", &[include_str!("shaders/loose.wgsl")]);
        let loose = [0, 1].map(|k| {
            bind(
                shop,
                "loose",
                c,
                &[
                    (0, Give::Uniform(params)),
                    (1, Give::Read(&sim.particle_buf)),
                    (2, Give::Tex(&shapes[k], D3)),
                    (4, Give::Smooth(&sampler)),
                    (20, Give::Read(&crest)),
                    (21, Give::Write(&taps)),
                    (24, Give::Write(&bits)),
                    (25, Give::Write(&todo)),
                ],
            )
        });
        let scene = include_str!("shaders/scene.wgsl");
        let knots = buffer("light net", ((NET[0] + 1) * (NET[1] + 1)) as u64 * 32, U::STORAGE);
        let knit_module = shop.module("knit", &[scene, include_str!("shaders/knit.wgsl")]);
        let beam_module = shop.module("beams", &[scene, include_str!("shaders/beams.wgsl")]);
        let beams = bind(
            shop,
            "beams",
            wgpu::ShaderStages::VERTEX_FRAGMENT,
            &[(0, Give::Uniform(params)), (26, Give::Read(&knots))],
        );
        let knit = [0, 1].map(|k| {
            bind(
                shop,
                "knit",
                c,
                &[
                    (0, Give::Uniform(params)),
                    (1, Give::Uniform(&eye_buf)),
                    (2, Give::Tex(&shapes[k], D3)),
                    (4, Give::Smooth(&sampler)),
                    (5, Give::Read(&sim.solid_buf)),
                    (7, Give::Read(&bricks)),
                    (12, Give::Tex(&sheets[0], D2)),
                    (13, Give::Tex(&others[k], D3)),
                    (26, Give::Write(&knots)),
                ],
            )
        });
        let add = wgpu::BlendComponent {
            src_factor: wgpu::BlendFactor::One,
            dst_factor: wgpu::BlendFactor::One,
            operation: wgpu::BlendOperation::Add,
        };
        let beam_pipe = shop.render(
            &beam_module,
            "beams",
            ["beam_vs", "beam_fs"],
            wgpu::PrimitiveTopology::TriangleList,
            HDR,
            Some(wgpu::BlendState { color: add, alpha: add }),
        );
        let make = |layout, entry| shop.compute(&field, layout, entry);

        Self {
            splat: (make("splat", "splat"), splat),
            lift: (make("lift", "lift"), lift),
            blur: (make("blur", "blur"), blur),
            shape: (make("shape", "shape"), shape),
            marks: (
                ["brick_mark", "brick_x", "brick_y", "brick_z"].map(|e| make("bricks", e)),
                marks,
            ),
            extras: (
                ["extras", "shine", "shine_clear"]
                    .map(|e| shop.compute(&extras_module, "extras", e)),
                extras,
            ),
            more: more
                .map(|g| ([make("splat", "splat_more"), make("shape more", "shape_more")], g)),
            others,
            airs,
            shine,
            knit: (shop.compute(&knit_module, "knit", "knit"), knit),
            beams: (beam_pipe, beams),
            crests: (shop.compute(&ripple_module, "ripples", "crests"), ripple[0].clone()),
            ripple: (
                ["ripple_a", "ripple_b"].map(|e| shop.compute(&ripple_module, "ripples", e)),
                ripple,
            ),
            loose: (
                ["loose_clear", "loose", "loose_close"]
                    .map(|e| shop.compute(&loose_module, "loose", e)),
                loose,
            ),
            ripple_tex: sheets[0].clone(),
            bits: bits.clone(),
            todo: todo.clone(),
            bits_module: shop.module("bits", &[scene, include_str!("shaders/bits.wgsl")]),
            net: net.clone(),
            floor,
            shapes,
            extras_tex,
            trace_module: shop.module("trace", &[scene, include_str!("shaders/trace.wgsl")]),
            post_module: shop.module("post", &[include_str!("shaders/post.wgsl")]),
            pipes: None,
            screen: None,
            frame: 0,
            was: None,
            rim: 1.4_f32.min(0.62 * sim.scene().size()[1]),
            lamp: 1.0,
            scale: 1.0,
            owned_buffers: vec![
                eye_buf.clone(),
                ink,
                bricks.clone(),
                net,
                knots,
                embers,
                crest,
                taps,
                bits,
                todo,
            ],
            owned_textures,
            eye_buf,
            bricks,
            sampler,
            format,
            fine,
            cells,
        }
    }

    fn fit(&mut self, shop: &Shop, sim: &Sim, size: [u32; 2]) {
        let device = &shop.device;
        if self.screen.as_ref().is_some_and(|s| s.size == size) {
            return;
        }
        self.screen = None;
        self.was = None;
        use wgpu::TextureUsages as T;
        let used = T::STORAGE_BINDING | T::TEXTURE_BINDING;
        let flat = |label, w, h, mips| {
            texture(device, label, [w, h, 1], mips, wgpu::TextureDimension::D2, used)
        };
        let [w, h] = size;
        let picture = flat("picture", w, h, 1);
        let clean = [flat("clean 0", w, h, 1), flat("clean 1", w, h, 1)];
        let [bw, bh] = [(w / 2).max(1), (h / 2).max(1)];
        let mips = BLOOMS.min(bw.min(bh).ilog2() + 1);
        let down = flat("bloom down", bw, bh, mips);
        let up = flat("bloom up", bw, bh, mips);
        let view = |t: &wgpu::Texture| t.create_view(&Default::default());
        let level = |t: &wgpu::Texture, i: u32| {
            t.create_view(&wgpu::TextureViewDescriptor {
                base_mip_level: i,
                mip_level_count: Some(1),
                ..Default::default()
            })
        };
        let c = wgpu::ShaderStages::COMPUTE;
        let picture_v = view(&picture);
        let clean_v = [view(&clean[0]), view(&clean[1])];
        let eye = &self.eye_buf;
        let smooth = &self.sampler;
        let trace = [0, 1].map(|k| {
            bind(
                shop,
                "trace",
                c,
                &[
                    (0, Give::Uniform(&sim.params_buf)),
                    (1, Give::Uniform(eye)),
                    (2, Give::Tex(&self.shapes[k], D3)),
                    (3, Give::Tex(&self.extras_tex, D3)),
                    (4, Give::Smooth(smooth)),
                    (5, Give::Read(&sim.solid_buf)),
                    (6, Give::Tex(&self.floor, D2)),
                    (7, Give::Read(&self.bricks)),
                    (8, Give::Read(&sim.grain_buf)),
                    (9, Give::Read(&sim.bond_buf)),
                    (10, Give::Read(&sim.facet_buf)),
                    (11, Give::Store(&picture_v, D2)),
                    (12, Give::Tex(&self.ripple_tex, D2)),
                    (13, Give::Tex(&self.others[k], D3)),
                    (14, Give::Tex(&self.shine, D3)),
                    (15, Give::Tex(&self.airs, D3)),
                    (16, Give::Read(&sim.skin_buf)),
                ],
            )
        });
        let bits = [0, 1].map(|k| {
            bind(
                shop,
                "loose bits",
                wgpu::ShaderStages::VERTEX_FRAGMENT,
                &[
                    (0, Give::Uniform(&sim.params_buf)),
                    (1, Give::Uniform(eye)),
                    (2, Give::Tex(&self.shapes[k], D3)),
                    (4, Give::Smooth(smooth)),
                    (5, Give::Read(&sim.solid_buf)),
                    (6, Give::Tex(&picture_v, D2)),
                    (7, Give::Read(&self.bricks)),
                    (13, Give::Tex(&self.others[k], D3)),
                    (24, Give::Read(&self.bits)),
                ],
            )
        });
        let post = |label,
                    stages,
                    from: &wgpu::TextureView,
                    past: &wgpu::TextureView,
                    to: Option<&wgpu::TextureView>| {
            let mut list = vec![
                (1, Give::Uniform(eye)),
                (2, Give::Tex(from, D2)),
                (3, Give::Tex(past, D2)),
                (4, Give::Smooth(smooth)),
            ];
            if let Some(to) = to {
                list.push((5, Give::Store(to, D2)));
            }
            bind(shop, label, stages, &list)
        };
        let resolve =
            [0, 1].map(|k| post("resolve", c, &picture_v, &clean_v[1 - k], Some(&clean_v[k])));
        let downs: Vec<_> = (0..mips).map(|i| level(&down, i)).collect();
        let ups: Vec<_> = (0..mips).map(|i| level(&up, i)).collect();
        // `past` goes unused when shrinking, but must not be what is written.
        let shrink = [0, 1].map(|k| {
            (0..mips as usize)
                .map(|i| {
                    let from = if i == 0 { &clean_v[k] } else { &downs[i - 1] };
                    post("shrink", c, from, &picture_v, Some(&downs[i]))
                })
                .collect::<Vec<_>>()
        });
        let grow: Vec<_> = (0..mips as usize - 1)
            .rev()
            .map(|i| {
                let past = if i + 2 == mips as usize { &downs[i + 1] } else { &ups[i + 1] };
                post("grow", c, &downs[i], past, Some(&ups[i]))
            })
            .collect();
        let last = if mips > 1 { &ups[0] } else { &downs[0] };
        let finish =
            [0, 1].map(|k| post("finish", wgpu::ShaderStages::FRAGMENT, &clean_v[k], last, None));

        if self.pipes.is_none() {
            self.pipes = Some(Pipes {
                trace: shop.compute(&self.trace_module, "trace", "draw"),
                resolve: shop.compute(&self.post_module, "resolve", "resolve"),
                shrink: shop.compute(&self.post_module, "shrink", "shrink"),
                grow: shop.compute(&self.post_module, "grow", "grow"),
                finish: shop.render(
                    &self.post_module,
                    "finish",
                    ["full_vs", "finish"],
                    wgpu::PrimitiveTopology::TriangleList,
                    self.format,
                    None,
                ),
                bits: shop.render(
                    &self.bits_module,
                    "loose bits",
                    ["bit_vs", "bit_fs"],
                    wgpu::PrimitiveTopology::TriangleStrip,
                    self.format,
                    Some(wgpu::BlendState::ALPHA_BLENDING),
                ),
            });
        }
        self.screen = Some(Screen {
            size,
            textures: [vec![picture, down, up], clean.into()].concat(),
            trace,
            resolve,
            shrink,
            grow,
            finish,
            bits,
        });
    }

    /// Draws the current state into `target`.
    #[allow(clippy::too_many_arguments)]
    pub fn draw(
        &mut self,
        shop: &Shop,
        queue: &wgpu::Queue,
        encoder: &mut wgpu::CommandEncoder,
        sim: &Sim,
        camera: &Camera,
        target: &wgpu::TextureView,
        size: [u32; 2],
    ) {
        self.draw_timed(shop, queue, encoder, sim, camera, target, size, None);
    }

    /// As `draw`, with a stopwatch on every stage.
    #[allow(clippy::too_many_arguments)]
    pub fn draw_timed(
        &mut self,
        shop: &Shop,
        queue: &wgpu::Queue,
        encoder: &mut wgpu::CommandEncoder,
        sim: &Sim,
        camera: &Camera,
        target: &wgpu::TextureView,
        size: [u32; 2],
        mut watch: Option<&mut Stopwatch>,
    ) {
        self.fit(shop, sim, size);
        let k = (self.frame % 2) as usize;
        let (pos, right, up, ahead) = camera.axes();
        let was = self.was.replace((pos, right, up, ahead, camera.lift));
        let still = was.is_some() as u32 as f32;
        let was = was.unwrap_or((pos, right, up, ahead, camera.lift));
        let scale = self.scale.clamp(0.2, 1.0);
        let small = size.map(|x| ((x as f32 * scale).round() as u32).clamp(1, x));
        let zoom = (camera.fov * 0.5).tan();
        let step = self.frame % 16 + 1;
        let eye = Eye {
            pos,
            aspect: size[0] as f32 / size[1] as f32,
            right,
            zoom,
            up,
            time: sim.params.time,
            ahead,
            rim: self.rim,
            was_pos: was.0,
            lift: camera.lift,
            was_right: was.1,
            frame: self.frame,
            was_up: was.2,
            sharp: 2.0 * zoom / size[1] as f32,
            was_ahead: was.3,
            was_lift: was.4,
            small: small.map(|x| x as f32),
            full: size.map(|x| x as f32),
            jitter: [halton(step, 2) - 0.5, halton(step, 3) - 0.5],
            lamp: self.lamp,
            still,
        };
        queue.write_buffer(&self.eye_buf, 0, bytes_of(&eye));

        let mut lap = |name| watch.as_mut().and_then(|w| w.lap(name));
        fn compute_pass<'a>(
            encoder: &'a mut wgpu::CommandEncoder,
            label: &str,
            lap: Option<(wgpu::QuerySet, u32)>,
        ) -> wgpu::ComputePass<'a> {
            encoder.begin_compute_pass(&wgpu::ComputePassDescriptor {
                label: Some(label),
                timestamp_writes: lap.as_ref().map(|(set, i)| wgpu::ComputePassTimestampWrites {
                    query_set: set,
                    beginning_of_pass_write_index: Some(*i),
                    end_of_pass_write_index: Some(*i + 1),
                }),
            })
        }
        let screen = self.screen.as_ref().unwrap();
        let pipes = self.pipes.as_ref().unwrap();
        {
            let mut p = compute_pass(encoder, "surfaces", lap("surfaces"));
            let mut run = |pipe: &wgpu::ComputePipeline, group: &wgpu::BindGroup, n: [u32; 3]| {
                p.set_pipeline(pipe);
                p.set_bind_group(0, group, &[]);
                p.dispatch_workgroups(n[0], n[1], n[2]);
            };
            let blocks = self.cells.map(|x| x.div_ceil(4));
            let fine = self.fine.map(|x| x.div_ceil(4));
            run(&self.splat.0, &self.splat.1, blocks);
            run(&self.lift.0, &self.lift.1, fine);
            run(&self.blur.0, &self.blur.1, fine);
            run(&self.shape.0, &self.shape.1[k], fine);
            if let Some((pipes, groups)) = &self.more {
                run(&pipes[0], &self.splat.1, blocks);
                run(&self.lift.0, &self.lift.1, fine);
                run(&self.blur.0, &self.blur.1, fine);
                run(&pipes[1], &groups[k], fine);
            }
            for m in &self.marks.0 {
                run(m, &self.marks.1[k], self.cells.map(|x| x.div_ceil(2).div_ceil(4)));
            }
            let lumps = self.cells.map(|x| x.div_ceil(8));
            let total: u32 = lumps.iter().product();
            run(&self.extras.0[2], &self.extras.1, [(4 * total).div_ceil(64), 1, 1]);
            run(&self.extras.0[0], &self.extras.1, blocks);
            run(&self.extras.0[1], &self.extras.1, lumps.map(|x| x.div_ceil(4)));
            let [x, _, z] = self.cells;
            run(&self.crests.0, &self.crests.1, [x.div_ceil(8), z.div_ceil(8), 1]);
            run(&self.loose.0[0], &self.loose.1[k], [1; 3]);
            run(&self.loose.0[1], &self.loose.1[k], [sim.count().div_ceil(64), 1, 1]);
            run(&self.loose.0[2], &self.loose.1[k], [1; 3]);
            for i in 0..2 {
                run(&self.ripple.0[i], &self.ripple.1[i], [SHEET[0] / 8, SHEET[1] / 8, 1]);
            }
        }
        {
            let mut p = compute_pass(encoder, "light on the floor", lap("light on the floor"));
            p.set_pipeline(&self.knit.0);
            p.set_bind_group(0, &self.knit.1[k], &[]);
            p.dispatch_workgroups((NET[0] + 1).div_ceil(8), (NET[1] + 1).div_ceil(8), 1);
        }
        {
            let timed = lap("light on the floor");
            let mut p = encoder.begin_render_pass(&wgpu::RenderPassDescriptor {
                label: Some("beams"),
                timestamp_writes: timed.as_ref().map(|(set, i)| wgpu::RenderPassTimestampWrites {
                    query_set: set,
                    beginning_of_pass_write_index: Some(*i),
                    end_of_pass_write_index: Some(*i + 1),
                }),
                color_attachments: &[Some(wgpu::RenderPassColorAttachment {
                    view: &self.floor,
                    depth_slice: None,
                    resolve_target: None,
                    ops: wgpu::Operations {
                        load: wgpu::LoadOp::Clear(wgpu::Color::TRANSPARENT),
                        store: wgpu::StoreOp::Store,
                    },
                })],
                ..Default::default()
            });
            p.set_pipeline(&self.beams.0);
            p.set_bind_group(0, &self.beams.1, &[]);
            p.set_index_buffer(self.net.slice(..), wgpu::IndexFormat::Uint32);
            let [w, h] = FLOOR.map(|x| x as f32);
            p.set_viewport(0.0, 0.0, w, h, 0.0, 1.0);
            p.draw_indexed(0..NET[0] * NET[1] * 6, 0, 0..3);
            for i in 0..4 {
                let (x, y) = ((i % 2) as f32 * 0.5 * w, h + (i / 2) as f32 * 0.5 * h);
                p.set_viewport(x, y, 0.5 * w, 0.5 * h, 0.0, 1.0);
                p.draw_indexed(0..NET[0] * NET[1] * 6, 0, 3 + i..4 + i);
            }
        }
        {
            let mut p = compute_pass(encoder, "tracing light", lap("tracing light"));
            p.set_pipeline(&pipes.trace);
            p.set_bind_group(0, &screen.trace[k], &[]);
            p.dispatch_workgroups(small[0].div_ceil(8), small[1].div_ceil(8), 1);
        }
        {
            let mut p = compute_pass(encoder, "clean-up", lap("clean-up"));
            let mut run = |pipe: &wgpu::ComputePipeline, group: &wgpu::BindGroup, n: [u32; 2]| {
                p.set_pipeline(pipe);
                p.set_bind_group(0, group, &[]);
                p.dispatch_workgroups(n[0].div_ceil(8).max(1), n[1].div_ceil(8).max(1), 1);
            };
            run(&pipes.resolve, &screen.resolve[k], size);
            let mip = |i: usize| size.map(|x| ((x / 2) >> i).max(1));
            for (i, g) in screen.shrink[k].iter().enumerate() {
                run(&pipes.shrink, g, mip(i));
            }
            let n = screen.grow.len();
            for (i, g) in screen.grow.iter().enumerate() {
                run(&pipes.grow, g, mip(n - 1 - i));
            }
        }
        {
            let timed = lap("finishing");
            let mut p = encoder.begin_render_pass(&wgpu::RenderPassDescriptor {
                label: Some("finish"),
                timestamp_writes: timed.as_ref().map(|(set, i)| wgpu::RenderPassTimestampWrites {
                    query_set: set,
                    beginning_of_pass_write_index: Some(*i),
                    end_of_pass_write_index: Some(*i + 1),
                }),
                color_attachments: &[Some(wgpu::RenderPassColorAttachment {
                    view: target,
                    depth_slice: None,
                    resolve_target: None,
                    ops: wgpu::Operations {
                        load: wgpu::LoadOp::Clear(wgpu::Color::BLACK),
                        store: wgpu::StoreOp::Store,
                    },
                })],
                ..Default::default()
            });
            p.set_pipeline(&pipes.finish);
            p.set_bind_group(0, &screen.finish[k], &[]);
            p.draw(0..3, 0..1);
            p.set_pipeline(&pipes.bits);
            p.set_bind_group(0, &screen.bits[k], &[]);
            p.draw_indirect(&self.todo, 0);
        }
        self.frame += 1;
    }

    /// Can it draw oil, honey, lava and rock?
    pub fn has_more(&self) -> bool {
        self.more.is_some()
    }

    /// Forgets earlier frames, for when the picture jumps.
    pub fn cut(&mut self) {
        self.was = None;
    }
}
