//! Plain data shared with the shaders. Layouts mirror `shaders/common.wgsl`
//! and `shaders/grid.wgsl`.

use bytemuck::{Pod, Zeroable};

pub const MAX_BODIES: usize = 64;
/// WebGPU starts at most 65,535 workgroups along one side, and each takes 64
/// particles.
pub const MAX_PARTICLES: u32 = 65_535 * 64;
pub const MAX_GRAINS: usize = 1024;
pub(crate) const MAX_BONDS: usize = 8192;
/// Places for bonds that form while running, after those.
pub(crate) const WELDS: usize = 6 * MAX_GRAINS;
pub(crate) const MAX_FACETS: usize = 2 * MAX_BONDS + 6 * MAX_GRAINS;
pub(crate) const BODY_SLOTS: usize = 16;
pub(crate) const GRAIN_SLOTS: usize = 20;
pub(crate) const PIECE_SLOTS: usize = 32;

/// Heat content of water, in "degrees of liquid water": melting takes 0 to
/// `FUSION`, boiling takes `BOIL_START` to `BOIL_END`.
pub const FUSION: f32 = 79.8;
pub const BOIL_START: f32 = 179.8;
pub const BOIL_END: f32 = 718.8;
/// Basalt in the same units: solid up to `ROCK_SOFT`, liquid from `ROCK_LIQUID`.
pub const ROCK_CAP: f32 = 0.25;
pub const ROCK_MELTS: f32 = 1050.0;
pub const ROCK_SOFT: f32 = 262.5;
pub const ROCK_LIQUID: f32 = 358.0;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
#[repr(u32)]
pub enum Kind {
    Water = 0,
    Ice = 1,
    Sand = 2,
    Jelly = 3,
    Oil = 4,
    Honey = 5,
    Lava = 6,
    Rock = 7,
    Steam = 8,
    /// Drained or burnt away: a free place in the list.
    Gone = 9,
}

impl From<u32> for Kind {
    fn from(k: u32) -> Self {
        use Kind::*;
        [Water, Ice, Sand, Jelly, Oil, Honey, Lava, Rock, Steam, Gone][k.min(9) as usize]
    }
}

#[derive(Clone, Copy, Debug, Pod, Zeroable)]
#[repr(C)]
pub struct Material {
    pub rho: f32,
    pub shear: f32,
    pub friction: f32,
    pub heat_cap: f32,
    pub conduct: f32,
    pub expand: f32,
    pub pull: f32,
    /// Kinematic viscosity, m^2/s, at 20 C (lava: just melted).
    pub thick: f32,
    /// How fast heat thins it, per degree C.
    pub thin: f32,
    pub pad: [f32; 3],
}

impl Material {
    /// In the order of `Kind`.
    pub fn table() -> [Material; 8] {
        // Effective conductivities (W/m K). The grid is far coarser than a
        // real thermal boundary layer, so water uses a turbulent value.
        let m = |rho, heat_cap, conduct: f32, expand| Material {
            rho,
            shear: 0.0,
            friction: 0.0,
            heat_cap,
            conduct: conduct / 4.186e6,
            expand,
            pull: 0.0,
            thick: 0.0,
            thin: 0.0,
            pad: [0.0; 3],
        };
        [
            m(1.0, 1.0, 40.0, 2.5e-4),
            m(0.917, 0.5, 20.0, 0.0),
            Material { shear: 30.0, friction: 1.15, ..m(1.6, 0.2, 5.0, 0.0) },
            Material { shear: 16.0, pull: 30.0, ..m(1.02, 0.9, 2.0, 0.0) },
            // Cooking oil: 0.07 Pa s, a tenth of that at 90 C.
            Material { thick: 7.6e-5, thin: 0.033, ..m(0.92, 0.48, 12.0, 7.0e-4) },
            // Honey: 10 Pa s, and it halves every 7 degrees.
            Material { thick: 7.0e-3, thin: 0.095, ..m(1.42, 0.57, 4.0, 3.0e-4) },
            // Basalt: 100 Pa s just melted.
            Material { thick: 3.7e-2, thin: 0.01, ..m(2.7, 0.25, 6.0, 0.0) },
            m(2.7, 0.25, 6.0, 0.0),
        ]
    }

    /// Thick enough to need the viscosity passes.
    pub fn is_syrup(kind: Kind) -> bool {
        matches!(kind, Kind::Oil | Kind::Honey | Kind::Lava | Kind::Rock)
    }
}

#[derive(Clone, Copy, Debug, Pod, Zeroable)]
#[repr(C)]
pub struct Params {
    pub n: [u32; 3],
    pub count: u32,
    pub h: f32,
    pub dt: f32,
    pub gravity: f32,
    pub time: f32,
    pub heat_dt: f32,
    pub air_temp: f32,
    pub air_rate: f32,
    pub body_count: u32,
    pub tool_ro: [f32; 3],
    pub tool_mode: u32,
    pub tool_rd: [f32; 3],
    pub tool_radius: f32,
    pub tool_turn: [f32; 3],
    pub tool_power: f32,
    pub tool_start: u32,
    pub blend: f32,
    /// How hard crowding is undone, as a share per step.
    pub drift: f32,
    pub frame: u32,
    pub frame_dt: f32,
    pub steam_share: f32,
    /// Stress that breaks a bond between ice grains, over water density.
    pub glue: f32,
    pub pad: u32,
    /// Drag on water that is almost still, per second.
    pub rest: f32,
    pub grain_count: u32,
    pub bond_count: u32,
    /// 1 when some liquid is thicker than water.
    pub syrup: u32,
    /// 1 when a fan is on.
    pub breeze: u32,
    pub snaps_at: u32,
    pub port_count: u32,
    /// 1 when something can burn.
    pub burns: u32,
    /// Drains: middle and radius.
    pub ports: [[f32; 4]; 8],
    /// Probes: place, and 1 if in use.
    pub probes: [[f32; 4]; 4],
    pub materials: [Material; 8],
}

#[derive(Clone, Copy, Debug, Pod, Zeroable)]
#[repr(C)]
pub struct Particle {
    pub x: [f32; 3],
    /// bits 0-3 kind, 4 grain edge, 8-17 grain, 24-31 seed
    pub tag: u32,
    pub v: [f32; 3],
    /// Heat content per unit mass.
    pub h: f32,
    pub c: [u32; 4],
    pub d: [u32; 4],
}

impl Particle {
    pub fn kind(&self) -> u32 {
        self.tag & 15
    }
    pub fn is(&self, k: Kind) -> bool {
        self.kind() == k as u32
    }
    pub fn grain(&self) -> u32 {
        (self.tag >> 8) & 1023
    }
    /// Mass, in grid cells full of water.
    pub fn mass(&self) -> f32 {
        half_to_f32((self.d[0] >> 16) as u16)
    }
}

pub(crate) fn f32_to_half(x: f32) -> u16 {
    let b = x.to_bits();
    let sign = ((b >> 16) & 0x8000) as u16;
    let e = ((b >> 23) & 0xff) as i32 - 112;
    if e <= 0 {
        return sign;
    }
    // Round to nearest; a carry correctly spills into the exponent.
    let m = (b & 0x7f_ffff) + 0x1000;
    (((e as u32) << 10) + (m >> 13)) as u16 | sign
}

pub(crate) fn half_to_f32(h: u16) -> f32 {
    let sign = ((h as u32) & 0x8000) << 16;
    let e = ((h as u32) >> 10) & 31;
    if e == 0 {
        return f32::from_bits(sign);
    }
    f32::from_bits(sign | ((e + 112) << 23) | (((h as u32) & 0x3ff) << 13))
}

#[derive(Clone, Copy, Debug, Pod, Zeroable)]
#[repr(C)]
pub struct Body {
    pub pos: [f32; 3],
    /// 0 for an empty slot, else as `Shape::code` has it.
    pub shape: u32,
    pub vel: [f32; 3],
    pub mass: f32,
    pub rot: [f32; 4],
    pub spin: [f32; 3],
    pub radius: f32,
    pub dims: [f32; 3],
    pub temp: f32,
    pub inertia: [f32; 3],
    pub heat_cap: f32,
    pub density: f32,
    pub exchange: f32,
    pub purse: f32,
    /// How fast a fan blows along its axis, m/s.
    pub wind: f32,
    pub color: [f32; 3],
    pub look: u32,
    /// Where it hangs: in the room, or on its mate's own axes.
    pub pivot: [f32; 3],
    /// 0 free, 1 fixed, 2 hinge, 3 locked.
    pub hold: u32,
    /// The same point on its own axes.
    pub arm: [f32; 3],
    /// The body it hangs on, -1 for the room.
    pub mate: i32,
    pub axle: [f32; 3],
    /// Speed its motor wants, rad/s.
    pub motor: f32,
    pub axis: [f32; 3],
    /// The most its motor can turn with. 0: no motor.
    pub torque: f32,
    /// Share of it left to burn; -1 if it cannot.
    pub fuel: f32,
    pub burn: f32,
    pub twist: f32,
    /// Wood behind each square metre of surface, kg; for anything else, its
    /// surface in square metres.
    pub depth: f32,
    /// Patches of skin at its surface, see fire.wgsl.
    pub patches: f32,
    /// Number of a grain of ice or rock it is frozen into, 0 for none, and over
    /// how many cells.
    pub grip: f32,
    pub grip_area: f32,
    pub spare: f32,
}

/// What the cursor points at.
#[derive(Clone, Copy, Debug, Default, Pod, Zeroable)]
#[repr(C)]
pub struct Pick {
    pub pos: [f32; 3],
    /// Slot of the body, -1 if it is none.
    pub body: i32,
    pub depth: f32,
    /// 0 nothing, 1 something in the tank, 2 its floor or a wall.
    pub hit: u32,
    pub pad: [u32; 2],
}

/// A rigid piece of ice, weighed afresh every frame from its particles.
#[derive(Clone, Copy, Debug, Pod, Zeroable)]
#[repr(C)]
pub struct Grain {
    pub pos: [f32; 3],
    pub mass: f32,
    pub vel: [f32; 3],
    pub size: f32,
    pub spin: [f32; 3],
    pub born: f32,
    pub prev: [f32; 3],
    pub first: u32,
    pub dq: [f32; 4],
    pub i0: [f32; 4],
    pub i1: [f32; 4],
    pub need: [f32; 3],
    pub faces: u32,
    pub phi: [f32; 3],
    pub held: f32,
    pub cpos: [f32; 3],
    pub cmass: f32,
    pub cvel: [f32; 3],
    /// 1 for rock, 0 for ice.
    pub rock: f32,
    pub cspin: [f32; 3],
    /// Seconds since it last grew.
    pub rested: f32,
    pub kick: [f32; 3],
    pub pad2: f32,
    pub twist: [f32; 3],
    pub pad3: f32,
    pub rot: [f32; 4],
    pub anchor: [f32; 3],
    pub pad4: f32,
}

/// A flat side of a grain, measured from the point it grew from. It shows
/// only once the bond behind it has broken (`u32::MAX`: always).
#[derive(Clone, Copy, Debug, Pod, Zeroable)]
#[repr(C)]
pub struct Facet {
    pub n: [f32; 3],
    pub d: f32,
    pub bond: u32,
    pub pad: [u32; 3],
}

/// What joins two grains. No strength left means broken.
#[derive(Clone, Copy, Debug, Pod, Zeroable)]
#[repr(C)]
pub struct Bond {
    pub a: u32,
    pub b: u32,
    /// Shared area, in cell faces.
    pub area: f32,
    pub strength: f32,
}
