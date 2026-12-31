//! Meltpool: a real-time multiphysics engine where everything affects
//! everything.
//!
//! One pressure holds water, ice, sand, jelly and rigid bodies apart, so any
//! of them can carry, push or drown any other. Heat moves between all of
//! them, and changes what they are.

mod camera;
mod sandbox;
mod scene;
pub mod scenes;
mod shape;
mod shop;
mod sim;
mod stopwatch;
mod tally;
mod types;
mod view;
mod voxels;

pub use camera::Camera;
pub use sandbox::{mul, Snapshot};
pub use scene::{turn_of, Block, Drain, Hinge, Hold, Scene, Solid, Tap};
pub use shape::Shape;
pub use shop::Shop;
pub use sim::{Sim, Tool};
pub use stopwatch::Stopwatch;
pub use tally::{BodyReading, ProbeReading, Tally, Totals};
pub use types::{
    Body, Bond, Grain, Kind, Material, Params, Particle, Pick, BOIL_END, BOIL_START, FUSION,
    MAX_BODIES, MAX_GRAINS, MAX_PARTICLES, ROCK_CAP, ROCK_LIQUID, ROCK_MELTS, ROCK_SOFT,
};
pub use view::View;
pub use voxels::{degrees, temp_of, warmth, Voxels};
