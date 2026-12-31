//! Owns the GPU buffers and runs the passes in order.

use crate::scene::{Block, Scene, Stuff, Tap};
use crate::shop::Shop;
use crate::stopwatch::Stopwatch;
use crate::tally::Totals;
use crate::types::*;
use bytemuck::{bytes_of, cast_slice, Zeroable};
use wgpu::util::DeviceExt;

/// What the cursor does to whatever it points at.
#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Tool {
    /// Pushes material along, or picks up a rigid body.
    Push,
    Heat,
    Freeze,
    /// Takes away whatever is near.
    Erase,
    /// Cuts ice, rock, sand and jelly right through.
    Cut,
    /// Does nothing but see what is there.
    Look,
}

/// How many workgroups a pass needs.
#[derive(Clone, Copy)]
enum Over {
    One,
    Particles,
    Blocks,
    BlockList,
    Rows,
    Columns,
    Cells,
    Faces,
    Grains,
    Bonds,
    Ice,
    Skin,
    Exactly([u32; 3]),
}

struct Step {
    pipeline: wgpu::ComputePipeline,
    group: usize,
    /// Which level of the pressure grid, as an offset into its settings.
    level: Option<u32>,
    over: Over,
}

/// A named run of passes, timed as one.
struct Stage {
    name: &'static str,
    steps: Vec<Step>,
}

pub struct Sim {
    pub params: Params,
    pub(crate) scene: Scene,
    pub(crate) params_buf: wgpu::Buffer,
    pub(crate) particle_buf: wgpu::Buffer,
    pub(crate) solid_buf: wgpu::Buffer,
    pub(crate) grid_buf: wgpu::Buffer,
    pub(crate) grain_buf: wgpu::Buffer,
    pub(crate) bond_buf: wgpu::Buffer,
    pub(crate) facet_buf: wgpu::Buffer,
    pub(crate) sum_buf: wgpu::Buffer,
    pub(crate) skin_buf: wgpu::Buffer,
    pub(crate) facet_count: usize,
    pub(crate) bin_buf: wgpu::Buffer,
    pub(crate) order_buf: wgpu::Buffer,
    ice_args: wgpu::Buffer,
    press_bufs: [wgpu::Buffer; 3],
    groups: Vec<wgpu::BindGroup>,
    bins: [Stage; 2],
    tidy: Stage,
    heat: Stage,
    ice_once: Stage,
    pick: Stage,
    spread: [Stage; 3],
    press: Stage,
    syrup: Stage,
    push: Stage,
    bodies: Stage,
    grains: Stage,
    gather: Stage,
    ice_last: Stage,
    gas: Stage,
    fire: Stage,
    pub(crate) capacity: u32,
    /// Bodies as last seen, or as last changed from here.
    pub(crate) mirror: Vec<Body>,
    /// How often they were changed from here.
    pub(crate) edits: u32,
    /// Free places at the end of the list once it is next put in order, and
    /// how often the list was cut short.
    pub(crate) free: u32,
    pub(crate) epoch: u32,
    /// What the hand is pouring, and what each tap still owes.
    pub(crate) hand: Option<Tap>,
    pub(crate) owed: Vec<f32>,
    pub(crate) drops: u32,
    pub(crate) warm_air: bool,
    pub(crate) icy: bool,
    pub(crate) stiff: bool,
    /// About how fast things move, m/s.
    pub(crate) pace: f32,
    /// Particles were added since they were last sorted.
    pub(crate) stale: bool,
    /// Everything to hand back to the GPU at once when the scene changes.
    owned: Vec<wgpu::Buffer>,
}

impl Drop for Sim {
    fn drop(&mut self) {
        self.owned.iter().for_each(wgpu::Buffer::destroy);
    }
}

const GRID: &str = include_str!("shaders/grid.wgsl");
const WEIGHTS: &str = include_str!("shaders/weights.wgsl");
pub(crate) const BLOCKS: &str = include_str!("shaders/blocks.wgsl");

/// Mirrors `Level` in press.wgsl.
#[derive(Clone, Copy, bytemuck::Pod, bytemuck::Zeroable)]
#[repr(C)]
struct Level {
    n: [u32; 3],
    start: u32,
    up: [u32; 3],
    up_start: u32,
    odd: u32,
    clamp: u32,
    size: f32,
    pad: u32,
}

/// Passes over the pressure grid: two rounds through all the levels, with one
/// sweep each way on the finest and two on the rest. One round is not enough
/// to keep a still pool still.
const CYCLES: usize = 2;
const FINE_SWEEPS: usize = 1;
const SWEEPS: usize = 2;
const LAST_SWEEPS: usize = 6;
/// Pairs of sweeps for thick liquids.
const SYRUP_ROUNDS: usize = 5;
const BOND_ROUNDS: usize = 6;
const JOIN_ROUNDS: usize = 10;
/// Particles are put back in memory order this often, in frames.
const TIDY_EVERY: u32 = 6;

/// Speed that sets the number of steps when sand or jelly is about, m/s.
const STIFF_SPEED: f32 = 8.5;
/// The same for water and ice, until it is known how fast they really move.
pub(crate) const FLOW_SPEED: f32 = 6.0;

/// Patches on the skin of each body, see fire.wgsl.
pub(crate) const SKIN: usize = 512;
pub(crate) fn fresh_skin(b: &Body) -> [f32; 4] {
    [b.temp, b.fuel.max(0.0), 0.0, 0.0]
}

fn padded(n: [u32; 3]) -> u32 {
    n.iter().map(|x| x + 2).product()
}

/// Leaves out as many as there are too many, evenly spread. Rounding can put a
/// tank a little over the most there can be.
fn thin(particles: &mut Vec<Particle>, most: usize) {
    // In 64 bits: in a browser `usize` has 32, too few for the products.
    let (all, most, mut i) = (particles.len() as u64, most as u64, 0);
    if all > most {
        particles.retain(|_| {
            i += 1;
            i * most / all > (i - 1) * most / all
        });
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn thins_evenly_to_the_most_there_can_be() {
        for (all, most) in [(1000, 1000), (1003, 1000), (4_300_000, MAX_PARTICLES as usize)] {
            let mut p: Vec<Particle> = (0..all)
                .map(|i| Particle { x: [i as f32, 0.0, 0.0], ..Zeroable::zeroed() })
                .collect();
            thin(&mut p, most);
            assert_eq!(p.len(), all.min(most));
            let gap = p.windows(2).map(|w| w[1].x[0] - w[0].x[0]).fold(0.0, f32::max);
            assert!(gap <= 2.0, "a hole of {gap}");
        }
    }
}

impl Sim {
    pub fn new(shop: &Shop, scene: &Scene) -> Self {
        let device = &shop.device;
        let Stuff { mut particles, mut grains, mut bonds, mut facets, .. } = scene.build();
        thin(&mut particles, MAX_PARTICLES as usize);
        let n = scene.cells;
        let count = particles.len() as u32;
        let capacity = scene.capacity.min(MAX_PARTICLES).max(count).max(1);
        let icy = grains.len() > 1
            || scene.solids.iter().any(|s| s.temp < 0.0)
            || scene.holds(&[Kind::Lava, Kind::Ice, Kind::Rock]);
        let mut bodies = [Body::zeroed(); MAX_BODIES];
        for (slot, solid) in bodies.iter_mut().zip(&scene.solids) {
            *slot = solid.body(scene.h, &scene.solids);
        }

        let mirror = bodies.to_vec();

        let mut params = Params::zeroed();
        params.n = n;
        params.count = count;
        params.h = scene.h;
        params.gravity = scene.gravity;
        params.air_temp = scene.air_temp;
        params.air_rate = scene.air_loss / 4.186e6;
        params.body_count = scene.solids.len().min(MAX_BODIES) as u32;
        params.tool_rd = [0.0, 0.0, 1.0];
        params.tool_radius = 0.3;
        params.drift = 0.25;
        params.rest = 2.0;
        params.glue = scene.toughness;
        let syrup = scene.holds(&[Kind::Oil, Kind::Honey, Kind::Lava, Kind::Rock]);
        params.syrup = syrup as u32;
        params.steam_share = if scene.steam { 0.35 } else { 0.0 };
        params.grain_count = grains.len() as u32;
        params.bond_count = bonds.len() as u32;
        params.materials = Material::table();
        params.burns = (scene.solids.iter().any(|s| s.look == 2 || s.temp > 150.0)
            || scene.holds(&[Kind::Oil, Kind::Lava])) as u32;
        params.breeze = scene.solids.iter().any(|s| s.wind != 0.0) as u32;

        use wgpu::BufferUsages as U;
        let buffer = |label, size: u64, usage| {
            device.create_buffer(&wgpu::BufferDescriptor {
                label: Some(label),
                size,
                usage,
                mapped_at_creation: false,
            })
        };
        let filled = |label, contents: &[u8], usage| {
            device.create_buffer_init(&wgpu::util::BufferInitDescriptor {
                label: Some(label),
                contents,
                usage,
            })
        };
        let data = U::STORAGE | U::COPY_SRC | U::COPY_DST;
        let room = capacity as u64 * size_of::<Particle>() as u64;

        // Pressure is solved on the full grid and on ever coarser copies.
        let mut levels: Vec<([u32; 3], u32)> = vec![(n, 0)];
        while levels.last().unwrap().0.iter().any(|&x| x > 3) {
            let (m, start) = *levels.last().unwrap();
            levels.push((m.map(|x| x.div_ceil(2)), start + padded(m)));
        }
        let total = levels.last().map(|(m, s)| (s + padded(*m)) as u64).unwrap();
        let stride = 256;
        let mut settings = vec![0u8; stride * 6 * levels.len()];
        for (i, &(m, start)) in levels.iter().enumerate() {
            let (up, up_start) = levels[i.saturating_sub(1)];
            for k in 0..6 {
                // 0 and 1 sweep the two halves of this level, 2 talks to the
                // finer one. 3 to 5 do the same for air, which may also pull.
                let top = k < 3 && if k == 2 { i <= 1 } else { i == 0 };
                let l = Level {
                    n: m,
                    start,
                    up,
                    up_start,
                    odd: (k % 3 == 1) as u32,
                    clamp: top as u32,
                    size: (1 << i) as f32,
                    pad: 0,
                };
                let at = stride * (6 * i + k);
                settings[at..at + size_of::<Level>()].copy_from_slice(bytes_of(&l));
            }
        }

        let slots = padded(n) as u64;
        let blocks = n.map(|x| x.div_ceil(4));
        // One more for the free places.
        let block_total = blocks.iter().product::<u32>() + 1;
        let rows = block_total.div_ceil(256);

        let params_buf = buffer("params", size_of::<Params>() as u64, U::UNIFORM | U::COPY_DST);
        let particle_buf = device.create_buffer(&wgpu::BufferDescriptor {
            label: Some("particles"),
            size: room,
            usage: data,
            mapped_at_creation: true,
        });
        {
            let bytes: &[u8] = cast_slice(&particles);
            let mut view = particle_buf.slice(..).get_mapped_range_mut().unwrap();
            view.slice(..bytes.len()).copy_from_slice(bytes);
        }
        particle_buf.unmap();
        let acc_buf = buffer("grid sums", slots * 17 * 4, U::STORAGE);
        let grid_buf = buffer("grid", slots * 11 * 16, data);
        let mut solids: Vec<u8> = cast_slice(&bodies).to_vec();
        solids.extend([0u8; 32]);
        let solid_buf = filled("solids", &solids, data);
        let facet_count = facets.len();
        facets.resize(MAX_FACETS, Facet::zeroed());
        let facet_buf = filled("ice facets", cast_slice(&facets), data);
        let mut blank = Grain::zeroed();
        blank.dq = [0.0, 0.0, 0.0, 1.0];
        blank.rot = blank.dq;
        grains.resize(MAX_GRAINS, blank);
        bonds.resize(MAX_BONDS + WELDS, Bond::zeroed());
        let grain_buf = filled("ice grains", cast_slice(&grains), data);
        let bond_buf = filled("ice bonds", cast_slice(&bonds), data);
        let sum_count = MAX_BODIES * BODY_SLOTS + MAX_GRAINS * (GRAIN_SLOTS + PIECE_SLOTS + 1) + 4;
        params.snaps_at = sum_count as u32 - 4;
        let sum_buf = buffer("sums", sum_count as u64 * 4, U::STORAGE | U::COPY_SRC);
        let skins: Vec<[f32; 4]> = bodies.iter().flat_map(|b| [fresh_skin(b); SKIN]).collect();
        let skin_buf = filled("skins", cast_slice(&skins), data);
        let list_buf = buffer("ice list", (capacity as u64 + 4) * 4, U::STORAGE);
        let ice_args = buffer("ice list size", 16, U::STORAGE | U::INDIRECT);
        let bin_buf = buffer("blocks", (2 * block_total + rows + 1) as u64 * 4, U::STORAGE);
        let order_buf = buffer("order", capacity as u64 * 4, U::STORAGE);
        let home_buf = buffer("blocks of particles", capacity as u64 * 4, U::STORAGE);
        let spare_buf = buffer("spare particles", room, U::STORAGE);
        let level_buf = filled("levels", &settings, U::UNIFORM);
        let link_buf = buffer("links", total * 16, U::STORAGE | U::COPY_SRC);
        let rhs_buf = buffer("right side", total * 4, U::STORAGE | U::COPY_SRC);
        let open_buf = buffer("open air", total * 8, U::STORAGE);
        let x_buf = buffer("pressure", total * 4, U::STORAGE | U::COPY_SRC);

        let owned: Vec<_> = [
            &params_buf,
            &particle_buf,
            &acc_buf,
            &grid_buf,
            &solid_buf,
            &grain_buf,
            &bond_buf,
            &facet_buf,
            &sum_buf,
            &skin_buf,
            &list_buf,
            &ice_args,
            &bin_buf,
            &order_buf,
            &home_buf,
            &spare_buf,
            &level_buf,
            &link_buf,
            &rhs_buf,
            &x_buf,
            &open_buf,
        ]
        .map(Clone::clone)
        .into();

        // Browsers allow eight storage buffers at a time, so passes that need
        // different ones get different groups.
        type Bound<'a> = Vec<(u32, &'a wgpu::Buffer)>;
        let sets: [(&'static str, Bound); 7] = [
            (
                "flow",
                vec![
                    (1, &particle_buf),
                    (2, &acc_buf),
                    (3, &grid_buf),
                    (4, &solid_buf),
                    (5, &grain_buf),
                    (7, &sum_buf),
                    (9, &bin_buf),
                    (10, &order_buf),
                ],
            ),
            (
                "rigid",
                vec![
                    (1, &particle_buf),
                    (2, &acc_buf),
                    (3, &grid_buf),
                    (4, &solid_buf),
                    (5, &grain_buf),
                    (6, &bond_buf),
                    (7, &sum_buf),
                    (8, &list_buf),
                ],
            ),
            ("list", vec![(8, &list_buf), (12, &ice_args)]),
            ("tidy", vec![(1, &particle_buf), (10, &order_buf), (11, &spare_buf)]),
            (
                "pressure",
                vec![(3, &grid_buf), (4, &link_buf), (5, &rhs_buf), (6, &x_buf), (7, &open_buf)],
            ),
            ("sort", vec![(1, &particle_buf), (9, &bin_buf), (10, &order_buf), (11, &home_buf)]),
            (
                "fire",
                vec![
                    (2, &acc_buf),
                    (3, &grid_buf),
                    (4, &solid_buf),
                    (7, &sum_buf),
                    (13, &skin_buf),
                ],
            ),
        ];
        let mut groups = Vec::new();
        for (label, bound) in &sets {
            let slot = |binding, ty, dynamic, size| wgpu::BindGroupLayoutEntry {
                binding,
                visibility: wgpu::ShaderStages::COMPUTE,
                ty: wgpu::BindingType::Buffer {
                    ty,
                    has_dynamic_offset: dynamic,
                    min_binding_size: size,
                },
                count: None,
            };
            let uniform = wgpu::BufferBindingType::Uniform;
            let storage = wgpu::BufferBindingType::Storage { read_only: false };
            let mut entries = vec![slot(0, uniform, false, None)];
            let mut bind =
                vec![wgpu::BindGroupEntry { binding: 0, resource: params_buf.as_entire_binding() }];
            if *label == "pressure" {
                let size = wgpu::BufferSize::new(size_of::<Level>() as u64);
                entries.push(slot(1, uniform, true, size));
                bind.push(wgpu::BindGroupEntry {
                    binding: 1,
                    resource: wgpu::BindingResource::Buffer(wgpu::BufferBinding {
                        buffer: &level_buf,
                        offset: 0,
                        size,
                    }),
                });
            }
            for (binding, b) in bound {
                entries.push(slot(*binding, storage, false, None));
                bind.push(wgpu::BindGroupEntry {
                    binding: *binding,
                    resource: b.as_entire_binding(),
                });
            }
            let layout = shop.layout(label, &entries);
            groups.push(device.create_bind_group(&wgpu::BindGroupDescriptor {
                label: Some(label),
                layout: &layout,
                entries: &bind,
            }));
        }

        let flow = shop.module("flow", &[GRID, BLOCKS, WEIGHTS, include_str!("shaders/flow.wgsl")]);
        let splat =
            shop.module("spread", &[GRID, BLOCKS, WEIGHTS, include_str!("shaders/spread.wgsl")]);
        let heat = shop.module("heat", &[GRID, BLOCKS, WEIGHTS, include_str!("shaders/heat.wgsl")]);
        let rigid = shop.module("rigid", &[GRID, WEIGHTS, include_str!("shaders/rigid.wgsl")]);
        let tidy = shop.module("tidy", &[include_str!("shaders/tidy.wgsl")]);
        let press = shop.module("pressure", &[include_str!("shaders/press.wgsl")]);
        let names = sets.each_ref().map(|s| s.0);
        let make = |module: &wgpu::ShaderModule, group: usize, entry: &str| {
            shop.compute(module, names[group], entry)
        };
        let stage = |name, module: &wgpu::ShaderModule, group, list: &[(&str, Over)]| Stage {
            name,
            steps: list
                .iter()
                .map(|&(entry, over)| Step {
                    pipeline: make(module, group, entry),
                    group,
                    level: None,
                    over,
                })
                .collect(),
        };

        let sort = shop.module("sort", &[BLOCKS, include_str!("shaders/sort.wgsl")]);
        let bins = [
            stage(
                "sort: count",
                &sort,
                5,
                &[
                    ("bin_clear", Over::BlockList),
                    ("bin_count", Over::Particles),
                    ("bin_rows", Over::Rows),
                    ("bin_sum", Over::One),
                ],
            ),
            stage("sort: place", &sort, 5, &[("bin_fill", Over::Particles)]),
        ];
        let tidy =
            stage("tidy", &tidy, 3, &[("tidy", Over::Particles), ("tidy_back", Over::Particles)]);
        let heat = stage(
            "heat",
            &heat,
            0,
            &[
                ("heat_p2g", Over::Blocks),
                ("heat_cells", Over::Cells),
                ("heat_bodies", Over::One),
                ("heat_spread", Over::Cells),
                ("heat_g2p", Over::Blocks),
                ("heat_settle", Over::One),
            ],
        );
        let mut ice_once = stage(
            "ice",
            &rigid,
            1,
            &[
                ("weld", Over::Cells),
                ("grip_bodies", Over::One),
                ("list_clear", Over::One),
                ("list_ice", Over::Particles),
            ],
        );
        ice_once.steps.extend(stage("", &rigid, 2, &[("list_close", Over::One)]).steps);
        ice_once.steps.extend(stage("", &rigid, 1, &[("grain_weigh", Over::Grains)]).steps);
        let (bond, skip) = (make(&rigid, 1, "join_bonds"), make(&rigid, 1, "join_skip"));
        for _ in 0..JOIN_ROUNDS {
            for (p, over) in [(&bond, Over::Bonds), (&skip, Over::Grains)] {
                ice_once.steps.push(Step { pipeline: p.clone(), group: 1, level: None, over });
            }
        }

        // The pressure solve: down through the levels and back up.
        let [set_up, coarsen, sweep, restrict, prolong, publish, air_set_up, air_settle] = [
            "set_up",
            "coarsen",
            "sweep",
            "restrict_",
            "prolong",
            "publish",
            "air_set_up",
            "air_settle",
        ]
        .map(|e| make(&press, 4, e));
        let solve =
            |first: &wgpu::ComputePipeline, last: &wgpu::ComputePipeline, set: usize, cycles| {
                let mut list = Vec::new();
                let mut add =
                    |p: &wgpu::ComputePipeline, level: usize, k: usize, size: [u32; 3]| {
                        list.push(Step {
                            pipeline: p.clone(),
                            group: 4,
                            level: Some(((6 * level + set + k) * stride) as u32),
                            over: Over::Exactly(size.map(|x| x.div_ceil(4))),
                        });
                    };
                let half = |m: [u32; 3]| [m[0].div_ceil(2), m[1], m[2]];
                add(first, 0, 0, n.map(|x| x + 1));
                for (i, &(m, _)) in levels.iter().enumerate().skip(1) {
                    add(&coarsen, i, 0, m.map(|x| x + 1));
                }
                let end = levels.len() - 1;
                let sweeps = |i| if i == 0 { FINE_SWEEPS } else { SWEEPS };
                for _ in 0..cycles {
                    for (i, &(m, _)) in levels.iter().enumerate() {
                        if i > 0 {
                            add(&restrict, i, 2, m);
                        }
                        for _ in 0..if i == end { LAST_SWEEPS } else { sweeps(i) } {
                            add(&sweep, i, 0, half(m));
                            add(&sweep, i, 1, half(m));
                        }
                    }
                    for i in (0..end).rev() {
                        let m = levels[i].0;
                        add(&prolong, i + 1, 2, m);
                        for _ in 0..sweeps(i) {
                            add(&sweep, i, 0, half(m));
                            add(&sweep, i, 1, half(m));
                        }
                    }
                }
                add(last, 0, 0, n);
                list
            };
        let press = Stage { name: "pressure", steps: solve(&set_up, &publish, 0, CYCLES) };
        let gas_module = shop.module("gas", &[GRID, include_str!("shaders/gas.wgsl")]);
        let mut gas = stage(
            "steam and foam",
            &gas_module,
            0,
            &[("puffs", Over::Particles), ("carry", Over::Cells), ("puffs_clear", Over::Cells)],
        );
        gas.steps.extend(solve(&air_set_up, &air_settle, 3, 2));

        let fire_module = shop.module("fire", &[GRID, include_str!("shaders/fire.wgsl")]);
        let fire = stage(
            "fire",
            &fire_module,
            6,
            &[("fire_skin", Over::Skin), ("fire_bodies", Over::One)],
        );

        let spread = [
            stage(
                "solids to grid",
                &rigid,
                1,
                &[
                    ("begin_bodies", Over::One),
                    ("begin_grains", Over::Grains),
                    ("ice_splat", Over::Ice),
                ],
            ),
            stage("particles to grid", &splat, 0, &[("p2g", Over::Blocks)]),
            stage(
                "adding up cells",
                &flow,
                0,
                &[("fill_cells", Over::Cells), ("fill_faces", Over::Faces)],
            ),
        ];
        let mut slow = vec![("slow_start", Over::Faces)];
        for _ in 0..SYRUP_ROUNDS {
            slow.extend([("slow_there", Over::Faces), ("slow_back", Over::Faces)]);
        }
        slow.push(("slow_done", Over::Faces));
        let syrup = stage("thick liquids", &flow, 0, &slow);
        let push = stage("push", &flow, 0, &[("push_faces", Over::Faces)]);
        let bodies =
            stage("bodies", &rigid, 1, &[("body_feel", Over::Faces), ("move_bodies", Over::One)]);
        let mut grain_steps = stage(
            "cracks",
            &rigid,
            1,
            &[
                ("ice_feel", Over::Ice),
                ("grain_free", Over::Grains),
                ("grip_free", Over::One),
                ("piece_solve", Over::Grains),
                ("grain_need", Over::Grains),
                ("grip_take", Over::One),
            ],
        );
        let (pull, relax) = (make(&rigid, 1, "bond_pull"), make(&rigid, 1, "grain_relax"));
        for _ in 0..BOND_ROUNDS {
            for (p, over) in [(&pull, Over::Bonds), (&relax, Over::Grains)] {
                grain_steps.steps.push(Step { pipeline: p.clone(), group: 1, level: None, over });
            }
        }
        grain_steps.steps.extend(
            stage("", &rigid, 1, &[("bond_break", Over::Bonds), ("grain_move", Over::Grains)])
                .steps,
        );
        let mut gather = stage("grid to particles", &rigid, 1, &[("drag_faces", Over::Faces)]);
        gather.steps.extend(stage("", &flow, 0, &[("g2p", Over::Blocks)]).steps);
        let ice_last =
            stage("ice", &rigid, 1, &[("ice_move", Over::Ice), ("grain_settle", Over::Grains)]);

        let mut sim = Self {
            params,
            scene: scene.clone(),
            params_buf,
            particle_buf,
            solid_buf,
            grid_buf,
            grain_buf,
            bond_buf,
            facet_buf,
            sum_buf,
            skin_buf,
            facet_count,
            stale: true,
            bin_buf,
            order_buf,
            ice_args,
            press_bufs: [link_buf, rhs_buf, x_buf],
            groups,
            bins,
            tidy,
            heat,
            ice_once,
            pick: stage(
                "cursor",
                &flow,
                0,
                &[("find_pick", Over::One), ("water_table", Over::Columns)],
            ),
            spread,
            press,
            syrup,
            push,
            bodies,
            grains: grain_steps,
            gather,
            ice_last,
            gas,
            fire,
            capacity,
            mirror,
            edits: 0,
            free: 0,
            epoch: 0,
            hand: None,
            owed: Vec::new(),
            drops: 0,
            warm_air: false,
            icy,
            pace: FLOW_SPEED,
            stiff: scene.holds(&[Kind::Sand, Kind::Jelly]),
            owned,
        };
        sim.set_taps(scene.taps.clone());
        sim.set_drains(scene.drains.clone());
        sim
    }

    /// Takes note of how fast things are moving, so that a calm pool gets by
    /// with fewer steps. The count is a few frames old by the time it is back,
    /// hence the margin: enough for anything that falls in the meantime.
    pub fn heed(&mut self, t: &Totals) {
        if t.edits == self.edits {
            self.mirror.copy_from_slice(&t.raw);
        }
        if t.epoch == self.epoch {
            self.free = t.gone;
            self.recycle(t.ice + t.rock + t.lava);
        }
        let bodies = t.bodies.iter().map(|b| b.speed).fold(0.0, f32::max);
        // Taps go on whatever else is calm.
        let taps = self.scene.taps.iter().chain(&self.hand).map(|t| t.speed + 1.5);
        let pace = t.speed.max(bodies) + 0.8;
        self.pace = taps.fold(pace, f32::max).min(FLOW_SPEED);
    }

    pub fn count(&self) -> u32 {
        self.params.count
    }

    pub fn particle_buffer(&self) -> &wgpu::Buffer {
        &self.particle_buf
    }

    pub fn grain_buffer(&self) -> &wgpu::Buffer {
        &self.grain_buf
    }

    pub fn bond_buffer(&self) -> &wgpu::Buffer {
        &self.bond_buf
    }

    /// Skins of the bodies, see fire.wgsl.
    pub fn skin_buffer(&self) -> &wgpu::Buffer {
        &self.skin_buf
    }

    /// Bodies, one after another.
    pub fn body_buffer(&self) -> &wgpu::Buffer {
        &self.solid_buf
    }

    /// Steps needed to cover `seconds`: things may cross about one cell in
    /// each, and half that when sand or jelly pushes sideways.
    pub fn substeps_for(&self, seconds: f32) -> u32 {
        let speed = if self.stiff { STIFF_SPEED } else { self.pace };
        (seconds * speed / self.scene.h).ceil().max(2.0) as u32
    }

    /// Advances the world by `seconds` using `substeps` mechanical steps and
    /// one heat step.
    pub fn advance(
        &mut self,
        queue: &wgpu::Queue,
        encoder: &mut wgpu::CommandEncoder,
        seconds: f32,
        substeps: u32,
    ) {
        self.advance_timed(queue, encoder, seconds, substeps, None);
    }

    /// As `advance`, with a stopwatch on every stage.
    pub fn advance_timed(
        &mut self,
        queue: &wgpu::Queue,
        encoder: &mut wgpu::CommandEncoder,
        seconds: f32,
        substeps: u32,
        watch: Option<&mut Stopwatch>,
    ) {
        self.run_taps(queue, seconds);
        // Anything below freezing can make ice, however it came to be that cold.
        self.icy |= self.scene.air_temp < 0.0
            || self.mirror.iter().any(|b| b.shape != 0 && b.exchange > 0.0 && b.temp < 0.0);
        self.params.dt = seconds / substeps as f32;
        self.params.frame_dt = seconds;
        self.params.heat_dt = seconds * self.scene.heat_speed;
        // Neighbours even out a little each frame. That is heat flow too, so
        // it has to slow down with the rest.
        self.params.blend = 0.02 * (self.scene.heat_speed / 60.0).min(1.0);
        queue.write_buffer(&self.params_buf, 0, bytes_of(&self.params));

        let mut plan: Vec<&Stage> = Vec::new();
        if std::mem::take(&mut self.stale) {
            plan.extend(&self.bins);
        }
        if self.params.frame.is_multiple_of(TIDY_EVERY) {
            plan.push(&self.tidy);
        }
        plan.push(&self.heat);
        if self.icy {
            plan.push(&self.ice_once);
        }
        plan.push(&self.pick);
        for i in 0..substeps {
            if i > 0 {
                plan.extend(&self.bins);
            }
            plan.extend(&self.spread);
            if self.params.syrup == 1 {
                plan.push(&self.syrup);
            }
            plan.extend([&self.press, &self.push, &self.bodies]);
            if self.icy {
                plan.push(&self.grains);
            }
            plan.push(&self.gather);
        }
        if self.icy {
            plan.push(&self.ice_last);
        }
        if self.params.burns == 1 {
            plan.push(&self.fire);
        }
        plan.push(&self.gas);
        // Left sorted, for the renderer and the next frame.
        plan.extend(&self.bins);

        self.run(encoder, &plan, watch);
        if self.params.frame.is_multiple_of(TIDY_EVERY) && self.free > 0 {
            // The list was put in order just now, free places last.
            self.params.count -= self.free.min(self.params.count);
            self.free = 0;
            self.epoch += 1;
        }
        self.params.time += seconds;
        self.params.frame += 1;
        self.params.tool_start = 0;
    }

    /// While time stands still: sees to it that whatever was added shows, and
    /// looks what is under the cursor.
    pub fn peek(&mut self, queue: &wgpu::Queue, encoder: &mut wgpu::CommandEncoder) {
        queue.write_buffer(&self.params_buf, 0, bytes_of(&self.params));
        let mut plan: Vec<&Stage> = Vec::new();
        if std::mem::take(&mut self.stale) {
            plan.extend(&self.bins);
        }
        plan.push(&self.pick);
        self.run(encoder, &plan, None);
        self.params.tool_start = 0;
    }

    fn run(
        &self,
        encoder: &mut wgpu::CommandEncoder,
        plan: &[&Stage],
        mut watch: Option<&mut Stopwatch>,
    ) {
        let mut open: Option<wgpu::ComputePass<'static>> = None;
        for stage in plan {
            let timed = watch.as_mut().and_then(|w| w.lap(stage.name));
            if timed.is_some() || open.is_none() {
                drop(open.take());
                let pass = encoder.begin_compute_pass(&wgpu::ComputePassDescriptor {
                    label: Some(stage.name),
                    timestamp_writes: timed.as_ref().map(|(set, i)| {
                        wgpu::ComputePassTimestampWrites {
                            query_set: set,
                            beginning_of_pass_write_index: Some(*i),
                            end_of_pass_write_index: Some(*i + 1),
                        }
                    }),
                });
                open = Some(pass.forget_lifetime());
            }
            let pass = open.as_mut().unwrap();
            let mut group = usize::MAX;
            for s in &stage.steps {
                let Some([x, y, z]) = self.size(s.over) else {
                    pass.set_pipeline(&s.pipeline);
                    if group != s.group {
                        pass.set_bind_group(0, &self.groups[s.group], &[]);
                        group = s.group;
                    }
                    pass.dispatch_workgroups_indirect(&self.ice_args, 0);
                    continue;
                };
                if x * y * z == 0 {
                    continue;
                }
                pass.set_pipeline(&s.pipeline);
                if let Some(offset) = s.level {
                    pass.set_bind_group(0, &self.groups[s.group], &[offset]);
                    group = usize::MAX;
                } else if group != s.group {
                    pass.set_bind_group(0, &self.groups[s.group], &[]);
                    group = s.group;
                }
                pass.dispatch_workgroups(x, y, z);
            }
        }
        drop(open);
    }

    /// Nothing means "ask the GPU".
    fn size(&self, over: Over) -> Option<[u32; 3]> {
        let n = self.params.n;
        let list = |x: u32| [x.div_ceil(64), 1, 1];
        let blocks = n.map(|x| x.div_ceil(4));
        let total = blocks.iter().product::<u32>() + 1;
        Some(match over {
            Over::One => [1; 3],
            Over::Particles => list(self.params.count),
            Over::Blocks | Over::Cells => blocks,
            Over::BlockList => list(total),
            Over::Rows => [total.div_ceil(256), 1, 1],
            Over::Columns => [n[0].div_ceil(8), n[2].div_ceil(8), 1],
            Over::Faces => n.map(|x| (x + 1).div_ceil(4)),
            Over::Grains | Over::Bonds | Over::Ice if !self.icy => [0; 3],
            Over::Grains => list(MAX_GRAINS as u32),
            Over::Bonds => list(self.params.bond_count + WELDS as u32),
            Over::Skin => [self.params.body_count * SKIN as u32 / 64, 1, 1],
            Over::Exactly(x) => x,
            Over::Ice => return None,
        })
    }

    pub fn set_heat_speed(&mut self, x: f32) {
        self.scene.heat_speed = x;
    }

    /// Gravity, m/s^2; the room's temperature, C; whether heat gets out.
    pub fn set_room(&mut self, gravity: f32, air: f32, open: bool) {
        (self.scene.gravity, self.scene.air_temp) = (gravity, air);
        self.scene.air_loss = if open { 15.0 } else { 0.0 };
        self.params.gravity = gravity;
        self.params.air_temp = air;
        self.params.air_rate = self.scene.air_loss / 4.186e6;
        self.scene.steam = open;
        self.params.steam_share = if open { 0.35 } else { 0.0 };
    }

    /// Up to four probes.
    pub fn set_probes(&mut self, at: &[[f32; 3]]) {
        self.params.probes =
            std::array::from_fn(|k| at.get(k).map_or([0.0; 4], |p| [p[0], p[1], p[2], 1.0]));
    }

    /// Presses the tool along a ray (world space). `turn` is how fast the ray
    /// direction is changing, per second.
    pub fn press(&mut self, tool: Tool, ro: [f32; 3], rd: [f32; 3], turn: [f32; 3], start: bool) {
        self.params.tool_mode = match tool {
            Tool::Push => 1,
            Tool::Heat => 2,
            Tool::Freeze => 3,
            Tool::Erase => 4,
            Tool::Cut => 5,
            Tool::Look => 6,
        };
        self.params.tool_power = match tool {
            Tool::Push => 1.5,   // m/s
            Tool::Heat => 130.0, // degrees of warm water a second
            Tool::Freeze => 60.0,
            _ => 0.0,
        };
        self.params.tool_ro = ro;
        self.params.tool_rd = rd;
        self.params.tool_turn = turn;
        if start {
            self.icy |= tool == Tool::Freeze;
            if tool == Tool::Heat {
                self.params.burns = 1;
                self.warm_air = true;
            }
            self.params.tool_start = 1;
        }
    }

    pub fn release(&mut self) {
        self.params.tool_mode = 0;
    }

    pub fn set_tool_radius(&mut self, r: f32) {
        self.params.tool_radius = r;
    }

    /// Adds a block of material while running. Returns false when full.
    pub fn add_block(&mut self, queue: &wgpu::Queue, block: &Block) -> bool {
        self.add_block_at(queue, block, [0.0; 3])
    }

    pub fn scene(&self) -> &Scene {
        &self.scene
    }

    #[doc(hidden)]
    pub fn debug_buffers(&self) -> (&wgpu::Buffer, &[wgpu::Buffer; 3]) {
        (&self.grid_buf, &self.press_bufs)
    }
}
