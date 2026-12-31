//! Changing a world while it runs: moving things, pouring, draining, and going
//! back to how it was.

use crate::scene::{
    fill, turn_of, turned, Drain, Hinge, Hold, Scene, Solid, Stuff, Tap, GRAIN_LIMIT,
};
use crate::shape::Shape;
use crate::shop::Shop;
use crate::sim::{fresh_skin, Sim, SKIN};
use crate::types::*;
use bytemuck::{bytes_of, cast_slice, Zeroable};

/// Everything needed to put a world back as it was.
pub struct Snapshot {
    parts: Vec<wgpu::Buffer>,
    params: Params,
    scene: Scene,
    mirror: Vec<Body>,
    facet_count: usize,
    flags: [bool; 3],
    pub bytes: u64,
}

impl Drop for Snapshot {
    fn drop(&mut self) {
        self.parts.iter().for_each(wgpu::Buffer::destroy);
    }
}

impl Solid {
    /// The other way round from `body`: what this body is, where it is now.
    pub fn from_body(b: &Body, all: &[Body]) -> Self {
        let mut s = Solid {
            shape: Shape::from_code(b.shape, b.dims),
            pos: b.pos,
            turn: turn_of(b.rot),
            vel: b.vel,
            // Burnt wood remembers what it weighed.
            density: b.density / if b.fuel >= 0.0 { 0.25 + 0.75 * b.fuel } else { 1.0 },
            temp: b.temp,
            heat_cap: b.heat_cap / b.mass.max(1e-9),
            exchange: b.exchange,
            color: b.color,
            look: b.look,
            hold: Hold::Free,
            wind: b.wind,
        };
        if b.fuel >= 0.0 {
            s.heat_cap = 0.4;
            s.temp = s.temp.min(80.0);
        }
        s.hold_as(b, all)
    }

    fn hold_as(mut self, b: &Body, all: &[Body]) -> Self {
        let mate =
            (b.mate >= 0).then(|| all.get(b.mate as usize)).flatten().filter(|m| m.shape != 0);
        let (at, axis) = match mate {
            None => (b.pivot, b.axis),
            Some(m) => {
                let r = turned(m.rot, b.pivot);
                (std::array::from_fn(|k| m.pos[k] + r[k]), turned(m.rot, b.axis))
            }
        };
        self.hold = match b.hold {
            1 => Hold::Fixed,
            2 => Hold::Hinge(Hinge {
                at,
                axis,
                on: mate.map(|_| b.mate as usize),
                speed: b.motor,
                // Back from the solver's units happens in `Sim::solid`.
                torque: b.torque,
            }),
            3 if mate.is_some() => Hold::Locked { to: b.mate as usize },
            _ => Hold::Free,
        };
        self
    }
}

impl Sim {
    /// The body in this slot as last seen, if there is one.
    pub fn solid(&self, slot: usize) -> Option<Solid> {
        let b = self.mirror.get(slot).filter(|b| b.shape != 0)?;
        let mut s = Solid::from_body(b, &self.mirror);
        if let Hold::Hinge(j) = &mut s.hold {
            j.torque *= 1000.0 * self.scene.h.powi(3);
        }
        Some(s)
    }

    /// All slots, with something harmless where one is empty.
    fn solids(&self) -> Vec<Solid> {
        (0..self.params.body_count as usize)
            .map(|i| self.solid(i).unwrap_or(Solid::steel_ball(0.1, [0.0; 3], 20.0)))
            .collect()
    }

    pub fn bodies(&self) -> &[Body] {
        &self.mirror
    }

    /// Changes a body in place. Only what `f` changes is sent to the GPU, so
    /// everything else goes on undisturbed.
    pub fn poke(&mut self, queue: &wgpu::Queue, slot: usize, f: impl FnOnce(&mut Body)) {
        let old = self.mirror[slot];
        let mut new = old;
        f(&mut new);
        let (a, b): (&[u32], &[u32]) =
            (cast_slice(std::slice::from_ref(&old)), cast_slice(std::slice::from_ref(&new)));
        let base = (slot * size_of::<Body>()) as u64;
        let mut i = 0;
        while i < a.len() {
            if a[i] == b[i] {
                i += 1;
                continue;
            }
            let from = i;
            while i < a.len() && a[i] != b[i] {
                i += 1;
            }
            queue.write_buffer(&self.solid_buf, base + from as u64 * 4, cast_slice(&b[from..i]));
        }
        self.mirror[slot] = new;
        self.edits += 1;
        self.pace = self.pace.max(2.5);
    }

    /// Puts a body in the first free slot. Nothing if there is none.
    pub fn add_solid(&mut self, queue: &wgpu::Queue, solid: &Solid) -> Option<usize> {
        let slot = self.mirror.iter().position(|b| b.shape == 0)?;
        self.set_solid(queue, slot, solid);
        Some(slot)
    }

    /// Puts this body in this slot, whatever was there.
    pub fn set_solid(&mut self, queue: &wgpu::Queue, slot: usize, solid: &Solid) {
        let b = solid.body(self.scene.h, &self.solids());
        self.mirror[slot] = b;
        self.edits += 1;
        self.params.body_count = self.params.body_count.max(slot as u32 + 1);
        queue.write_buffer(&self.solid_buf, (slot * size_of::<Body>()) as u64, bytes_of(&b));
        let skin = [fresh_skin(&b); SKIN];
        queue.write_buffer(&self.skin_buf, (slot * size_of_val(&skin)) as u64, cast_slice(&skin));
        self.icy |= solid.temp < 0.0;
        self.pace = crate::sim::FLOW_SPEED;
        self.notice();
        self.params.burns |= (solid.temp > 150.0) as u32;
    }

    /// Swaps a body for another version of itself, moving and burning on as
    /// it was.
    pub fn change_solid(&mut self, queue: &wgpu::Queue, slot: usize, solid: &Solid) {
        let mut new = solid.body(self.scene.h, &self.solids());
        let wood = self.mirror[slot].fuel >= 0.0;
        self.poke(queue, slot, |b| {
            (new.pos, new.rot, new.vel, new.spin) = (b.pos, b.rot, b.vel, b.spin);
            if b.fuel >= 0.0 && new.fuel >= 0.0 {
                let k = 0.25 + 0.75 * b.fuel;
                new.fuel = b.fuel;
                new.density *= k;
                new.mass *= k;
                new.inertia = new.inertia.map(|i| i * k);
            }
            // Still frozen in, if it was.
            (new.grip, new.grip_area, new.purse) = (b.grip, b.grip_area, b.purse);
            new.patches = b.patches;
            new.burn = if new.fuel >= 0.0 { b.burn } else { 0.0 };
            *b = new;
        });
        if !wood && self.mirror[slot].fuel >= 0.0 {
            // Its skin has never been wood, and would pass for burnt out.
            let skin = [fresh_skin(&self.mirror[slot]); SKIN];
            let at = (slot * size_of_val(&skin)) as u64;
            queue.write_buffer(&self.skin_buf, at, cast_slice(&skin));
        }
        self.notice();
    }

    /// Makes a wooden body as burnt as this, and burning over that share of its
    /// surface: for a world that was saved with a fire in it. Which patches were
    /// alight is not saved, so they come back spread evenly.
    pub fn relight(&mut self, queue: &wgpu::Queue, slot: usize, fuel: f32, burn: f32) {
        if self.mirror[slot].shape == 0 || self.mirror[slot].fuel < 0.0 {
            return;
        }
        let (fuel, burn) = (fuel.clamp(0.0, 1.0), burn.clamp(0.0, 1.0));
        self.poke(queue, slot, |b| {
            let k = (0.25 + 0.75 * fuel) / (0.25 + 0.75 * b.fuel);
            (b.fuel, b.burn) = (fuel, burn);
            b.density *= k;
            b.mass *= k;
            b.inertia = b.inertia.map(|i| i * k);
        });
        let cold = self.mirror[slot].temp;
        let skin: [[f32; 4]; SKIN] = std::array::from_fn(|i| {
            let lit = ((i as u32).wrapping_mul(2654435761) >> 16) as f32 / 65536.0 < burn;
            if lit {
                [650.0, fuel, 0.0, 1.0]
            } else {
                [cold, fuel, 0.0, 0.0]
            }
        });
        queue.write_buffer(&self.skin_buf, (slot * size_of_val(&skin)) as u64, cast_slice(&skin));
        self.params.burns = 1;
        self.notice();
    }

    pub fn remove_solid(&mut self, queue: &wgpu::Queue, slot: usize) {
        self.poke(queue, slot, |b| b.shape = 0);
        for i in 0..self.mirror.len() {
            if self.mirror[i].shape != 0 && self.mirror[i].mate == slot as i32 {
                self.poke(queue, i, |b| {
                    b.mate = -1;
                    b.hold = 0;
                });
            }
        }
        while self.params.body_count > 0
            && self.mirror[self.params.body_count as usize - 1].shape == 0
        {
            self.params.body_count -= 1;
        }
        self.notice();
    }

    /// Puts a body somewhere else, at rest. What hangs on it comes along, and
    /// so does the point it hangs from.
    pub fn place(&mut self, queue: &wgpu::Queue, slot: usize, pos: [f32; 3], rot: [f32; 4]) {
        let old = self.mirror[slot];
        let back = [-old.rot[0], -old.rot[1], -old.rot[2], old.rot[3]];
        let by = mul(rot, back);
        let along = |x: [f32; 3]| -> [f32; 3] {
            let r = turned(by, std::array::from_fn(|k| x[k] - old.pos[k]));
            std::array::from_fn(|k| pos[k] + r[k])
        };
        self.poke(queue, slot, |b| {
            (b.pos, b.rot, b.vel, b.spin) = (pos, rot, [0.0; 3], [0.0; 3]);
            if b.hold >= 2 && b.mate < 0 {
                b.pivot = along(b.pivot);
                b.axis = turned(by, b.axis);
            }
        });
        for i in 0..self.mirror.len() {
            let m = self.mirror[i];
            if i != slot && m.shape != 0 && m.hold >= 2 && m.mate == slot as i32 {
                self.poke(queue, i, |b| {
                    (b.pos, b.rot, b.vel, b.spin) =
                        (along(m.pos), mul(by, m.rot), [0.0; 3], [0.0; 3]);
                });
            }
        }
    }

    /// Looks again at which parts of the engine are needed.
    fn notice(&mut self) {
        let s = &self.scene;
        let live = || self.mirror.iter().filter(|b| b.shape != 0);
        self.params.burns = (live().any(|b| b.look == 2 || b.temp > 150.0)
            || self.params.burns == 1 && self.warm_air
            || s.holds(&[Kind::Oil, Kind::Lava])) as u32;
        self.params.breeze = live().any(|b| b.wind != 0.0) as u32;
    }

    /// Notes that some of this has come in.
    pub(crate) fn has(&mut self, kind: Kind) {
        self.icy |= matches!(kind, Kind::Ice | Kind::Rock | Kind::Lava);
        if Material::is_syrup(kind) {
            self.params.syrup = 1;
        }
        self.stiff |= matches!(kind, Kind::Sand | Kind::Jelly);
        if matches!(kind, Kind::Oil | Kind::Lava) {
            self.params.burns = 1;
            self.warm_air = true;
        }
    }

    /// Does the renderer need its second set of surfaces, and has it none?
    pub fn wants_more(&self) -> bool {
        self.params.syrup == 1
    }

    /// Room left in the list of particles.
    pub fn room(&self) -> u32 {
        self.capacity - self.params.count
    }

    pub(crate) fn push_stuff(&mut self, queue: &wgpu::Queue, new: &Stuff) -> bool {
        let had = self.params.grain_count as usize;
        let bonds = self.params.bond_count as usize;
        let n = new.particles.len() as u32;
        if self.params.count + n > self.capacity {
            return false;
        }
        let at = |i: usize, size: usize| (i * size) as u64;
        let write = |b: &wgpu::Buffer, at: u64, x: &[u8]| {
            if !x.is_empty() {
                queue.write_buffer(b, at, x);
            }
        };
        if new.grains.len() > had {
            write(&self.grain_buf, at(had, size_of::<Grain>()), cast_slice(&new.grains[had..]));
            self.params.grain_count = new.grains.len() as u32;
        }
        write(&self.bond_buf, at(bonds, size_of::<Bond>()), cast_slice(&new.bonds));
        write(&self.facet_buf, at(self.facet_count, size_of::<Facet>()), cast_slice(&new.facets));
        let end = at(self.params.count as usize, size_of::<Particle>());
        write(&self.particle_buf, end, cast_slice(&new.particles));
        self.facet_count += new.facets.len();
        self.params.bond_count += new.bonds.len() as u32;
        self.params.count += n;
        self.stale = true;
        true
    }

    pub fn taps(&self) -> &[Tap] {
        &self.scene.taps
    }

    pub fn set_taps(&mut self, taps: Vec<Tap>) {
        taps.iter().for_each(|t| self.has(t.kind));
        self.scene.taps = taps;
        self.owed.resize(self.scene.taps.len() + 1, 0.0);
    }

    pub fn set_drains(&mut self, drains: Vec<Drain>) {
        self.scene.drains = drains;
        self.params.ports = [[0.0; 4]; 8];
        let n = self.scene.drains.len().min(8);
        for (p, d) in self.params.ports.iter_mut().zip(&self.scene.drains) {
            *p = [d.pos[0], d.pos[1], d.pos[2], d.radius];
        }
        self.params.port_count = n as u32;
    }

    /// Pours from here until told otherwise.
    pub fn pour(&mut self, tap: Option<Tap>) {
        if let Some(t) = &tap {
            self.has(t.kind);
        }
        self.hand = tap;
    }

    /// Lets every tap run for `dt` seconds.
    pub(crate) fn run_taps(&mut self, queue: &wgpu::Queue, dt: f32) {
        let taps: Vec<Tap> = self.scene.taps.iter().copied().chain(self.hand).collect();
        let hand = self.hand.is_some();
        self.owed.resize(self.scene.taps.len() + 1, 0.0);
        let h = self.scene.h;
        let size = self.scene.size();
        let last = self.owed.len() - 1;
        for (i, t) in taps.iter().enumerate() {
            let slot = if hand && i == taps.len() - 1 { last } else { i };
            let area = std::f32::consts::PI * t.radius * t.radius;
            let edge = 0.3 * h;
            let inside = |p: [f32; 3]| -> [f32; 3] {
                std::array::from_fn(|k| p[k].clamp(edge, size[k] - edge))
            };
            let [u, v] = across(t.dir);
            if matches!(t.kind, Kind::Ice | Kind::Rock) {
                // Solid stuff comes in lumps.
                // At least two cells wide, which on the coarsest grid is over 0.2 m.
                let side = (0.9 * t.radius).min(0.2).max(2.0 * h);
                self.owed[slot] += area * t.speed * dt / side.powi(3) * 0.45;
                if self.owed[slot] >= 1.0 {
                    self.owed[slot] -= 1.0;
                    self.drops += 1;
                    let a = self.drops as f32 * 2.4;
                    let r = 0.5 * t.radius * (self.drops as f32 * 0.618).fract().sqrt();
                    let c: [f32; 3] = std::array::from_fn(|k| {
                        (t.pos[k] + r * (u[k] * a.cos() + v[k] * a.sin()))
                            .clamp(0.5 * side + 0.01, size[k] - 0.5 * side - 0.01)
                    });
                    let snap = |x: f32| (x * 2.0 / h).round() * h / 2.0;
                    let lo = c.map(|x| snap(x - 0.5 * side));
                    let hi = std::array::from_fn(|k| lo[k] + snap(side));
                    let block =
                        crate::scene::Block { kind: t.kind, min: lo, max: hi, temp: t.temp };
                    let v0 = t.dir.map(|d| d * t.speed);
                    self.add_block_at(queue, &block, v0);
                }
                continue;
            }
            let each = h * h * h / 8.0;
            self.owed[slot] += area * t.speed * dt / each;
            let n = (self.owed[slot] as u32).min(self.capacity - self.params.count).min(20_000);
            self.owed[slot] = (self.owed[slot] - self.owed[slot].floor()).max(0.0);
            if n == 0 {
                continue;
            }
            let mat = Material::table()[t.kind as usize];
            let mass = f32_to_half(mat.rho / 8.0 / (1.0 + mat.expand * t.temp)) as u32;
            let heat = Scene::heat_of(t.kind, t.temp);
            let vel = t.dir.map(|d| d * t.speed);
            let new: Vec<Particle> = (0..n)
                .map(|_| {
                    // Evenly spread, never the same twice.
                    self.drops = self.drops.wrapping_add(1);
                    let q = |k: f64| (self.drops as f64 * k).fract() as f32;
                    let (r, a) = (t.radius * q(0.8191725).sqrt(), 6.2831855 * q(0.6710436));
                    let l = q(0.5497005) * t.speed * dt;
                    let x = inside(std::array::from_fn(|k| {
                        t.pos[k] + r * (u[k] * a.cos() + v[k] * a.sin()) + t.dir[k] * l
                    }));
                    Particle {
                        x,
                        tag: t.kind as u32 | (self.drops.wrapping_mul(2654435761) >> 24) << 24,
                        v: vel,
                        h: heat,
                        c: [0; 4],
                        d: [mass << 16, 0, 0, 0],
                    }
                })
                .collect();
            self.push_stuff(queue, &Stuff { particles: new, ..Default::default() });
        }
    }

    /// Adds a block of material that is already moving.
    pub fn add_block_at(
        &mut self,
        queue: &wgpu::Queue,
        block: &crate::scene::Block,
        vel: [f32; 3],
    ) -> bool {
        let had = self.params.grain_count as usize;
        let mut new = Stuff {
            grains: vec![Grain::zeroed(); had],
            bond_base: self.params.bond_count as usize,
            facet_base: self.facet_count,
            ..Default::default()
        };
        fill(&self.scene, block, &[], &[], &mut new, None);
        new.particles.iter_mut().for_each(|p| p.v = vel);
        new.grains.iter_mut().skip(had).for_each(|g| g.vel = vel);
        self.has(block.kind);
        self.push_stuff(queue, &new)
    }

    /// Once all ice and rock are gone, their numbers can be used again.
    pub(crate) fn recycle(&mut self, hard: f32) {
        if hard <= 0.0 && self.params.grain_count as usize > GRAIN_LIMIT / 2 {
            self.params.grain_count = 1;
            self.params.bond_count = 0;
            self.facet_count = 0;
        }
    }

    // ---- going back -----------------------------------------------------

    fn kept(&self) -> Vec<(&wgpu::Buffer, u64, u64)> {
        let slots = self.params.n.iter().map(|x| x + 2).product::<u32>() as u64;
        let mut all = vec![
            (&self.particle_buf, 0, self.params.count as u64 * size_of::<Particle>() as u64),
            (&self.solid_buf, 0, self.solid_buf.size()),
            (&self.grain_buf, 0, self.grain_buf.size()),
            (&self.bond_buf, 0, self.bond_buf.size()),
            (&self.facet_buf, 0, self.facet_buf.size()),
            (&self.skin_buf, 0, self.skin_buf.size()),
        ];
        // Smoke, steam and flames too, unless the tank is huge.
        if slots * 32 < 24 << 20 {
            all.push((&self.grid_buf, slots * 6 * 16, slots * 2 * 16));
        }
        all
    }

    /// Copies the whole world aside. Submit the encoder to make it so.
    pub fn snapshot(&self, shop: &Shop, encoder: &mut wgpu::CommandEncoder) -> Snapshot {
        let mut bytes = 0;
        let parts = self
            .kept()
            .into_iter()
            .map(|(from, at, size)| {
                let to = shop.device.create_buffer(&wgpu::BufferDescriptor {
                    label: Some("kept"),
                    size: size.max(16),
                    usage: wgpu::BufferUsages::COPY_SRC | wgpu::BufferUsages::COPY_DST,
                    mapped_at_creation: false,
                });
                if size > 0 {
                    encoder.copy_buffer_to_buffer(from, at, &to, 0, size);
                }
                bytes += size;
                to
            })
            .collect();
        let mut scene = self.scene.clone();
        scene.capacity = self.capacity;
        Snapshot {
            parts,
            params: self.params,
            scene,
            mirror: self.mirror.clone(),
            facet_count: self.facet_count,
            flags: [self.icy, self.stiff, self.warm_air],
            bytes,
        }
    }

    /// Does this one fit, or does it need an engine of another size first?
    pub fn fits(&self, s: &Snapshot) -> bool {
        self.params.n == s.params.n && self.scene.h == s.scene.h && self.capacity >= s.params.count
    }

    pub fn restore(&mut self, encoder: &mut wgpu::CommandEncoder, s: &Snapshot) {
        let p = &self.params;
        self.params = Params { time: p.time, frame: p.frame, tool_mode: 0, ..s.params };
        for ((to, at, size), from) in self.kept().into_iter().zip(&s.parts) {
            if size > 0 {
                encoder.copy_buffer_to_buffer(from, 0, to, at, size);
            }
        }
        self.scene = Scene { capacity: self.scene.capacity, ..s.scene.clone() };
        self.mirror = s.mirror.clone();
        self.facet_count = s.facet_count;
        [self.icy, self.stiff, self.warm_air] = s.flags;
        self.hand = None;
        self.stale = true;
        self.edits += 1;
        self.epoch += 1;
        self.free = 0;
        self.pace = crate::sim::FLOW_SPEED;
    }
}

impl Snapshot {
    /// The bare tank it belongs in.
    pub fn scene(&self) -> Scene {
        Scene {
            blocks: Vec::new(),
            voxels: None,
            capacity: self.scene.capacity,
            ..self.scene.clone()
        }
    }
}

pub fn mul(a: [f32; 4], b: [f32; 4]) -> [f32; 4] {
    [
        a[3] * b[0] + a[0] * b[3] + a[1] * b[2] - a[2] * b[1],
        a[3] * b[1] - a[0] * b[2] + a[1] * b[3] + a[2] * b[0],
        a[3] * b[2] + a[0] * b[1] - a[1] * b[0] + a[2] * b[3],
        a[3] * b[3] - a[0] * b[0] - a[1] * b[1] - a[2] * b[2],
    ]
}

/// Two directions square to this one.
fn across(d: [f32; 3]) -> [[f32; 3]; 2] {
    let cross = |a: [f32; 3], b: [f32; 3]| {
        [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]]
    };
    let u = cross(d, if d[1].abs() > 0.8 { [1.0, 0.0, 0.0] } else { [0.0, 1.0, 0.0] });
    let l = u.iter().map(|x| x * x).sum::<f32>().sqrt().max(1e-6);
    let u = u.map(|x| x / l);
    [u, cross(d, u)]
}
