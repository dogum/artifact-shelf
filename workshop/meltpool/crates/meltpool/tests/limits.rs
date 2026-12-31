//! Keeps the shaders inside the size limits of the WebGPU standard.
//!
//! Browsers do not all enforce these. Chrome let an 11 KB private table
//! through that Safari refused, so check here instead of finding out there.

use naga::proc::Layouter;
use naga::valid::{Capabilities, ValidationFlags, Validator};
use naga::AddressSpace;

const PRIVATE: u32 = 8192;
const FUNCTION: u32 = 8192;
const WORKGROUP: u32 = 16384;
const STORAGE_BUFFERS: u32 = 8;
const STORAGE_TEXTURES: u32 = 4;

macro_rules! parts {
    ($($name:literal: $($file:literal)*;)*) => {
        &[$(($name, &[
            include_str!("../src/shaders/common.wgsl"),
            $(include_str!(concat!("../src/shaders/", $file, ".wgsl")),)*
        ])),*]
    };
}
const SHADERS: &[(&str, &[&str])] = parts! {
    "spread": "grid" "blocks" "weights" "spread";
    "flow": "grid" "blocks" "weights" "flow";
    "heat": "grid" "blocks" "weights" "heat";
    "rigid": "grid" "weights" "rigid";
    "gas": "grid" "gas";
    "fire": "grid" "fire";
    "press": "press";
    "tidy": "tidy";
    "sort": "blocks" "sort";
    "tally": "tally";
    "field": "blocks" "field";
    "extras": "extras";
    "ripple": "ripple";
    "loose": "loose";
    "knit": "scene" "knit";
    "beams": "scene" "beams";
    "trace": "scene" "trace";
    "bits": "scene" "bits";
};

#[test]
fn shaders_fit_every_browser() {
    let mut wrong = Vec::new();
    let mut all: Vec<_> = SHADERS.iter().map(|(n, p)| (*n, p.join("\n"))).collect();
    all.push(("post", include_str!("../src/shaders/post.wgsl").into()));
    for (name, source) in &all {
        let module = naga::front::wgsl::parse_str(source).unwrap_or_else(|e| panic!("{name}: {e}"));
        let info = Validator::new(
            ValidationFlags::all(),
            Capabilities::default() | Capabilities::SHADER_FLOAT16_IN_FLOAT32,
        )
        .validate(&module)
        .unwrap_or_else(|e| panic!("{name}: {e:?}"));
        let mut layout = Layouter::default();
        layout.update(module.to_ctx()).expect(name);

        let mut check = |what: String, got: u32, most: u32| {
            if got > most {
                wrong.push(format!("{name}: {what} is {got}, over {most}"));
            }
            got
        };
        // Counted over the whole file, which is stricter than the standard
        // but is what at least one browser has done.
        let total = |space: AddressSpace| {
            let all = module.global_variables.iter().filter(|(_, v)| v.space == space);
            all.map(|(_, v)| layout[v.ty].size).sum::<u32>()
        };
        let private = check("private bytes".into(), total(AddressSpace::Private), PRIVATE);
        let shared = check("workgroup bytes".into(), total(AddressSpace::WorkGroup), WORKGROUP);
        let entries = module.entry_points.iter().map(|e| &e.function);
        let largest = module
            .functions
            .iter()
            .map(|(_, f)| f)
            .chain(entries)
            .map(|f| f.local_variables.iter().map(|(_, v)| layout[v.ty].size).sum::<u32>())
            .max()
            .unwrap_or(0);
        let largest = check("largest function's bytes".into(), largest, FUNCTION);

        let (mut most_buffers, mut most_textures) = (0, 0);
        for (i, entry) in module.entry_points.iter().enumerate() {
            let uses = info.get_entry_point(i);
            let (mut buffers, mut textures) = (0, 0);
            for (handle, v) in module.global_variables.iter() {
                if uses[handle].is_empty() {
                    continue;
                }
                buffers += matches!(v.space, AddressSpace::Storage { .. }) as u32;
                if let naga::TypeInner::Image { class: naga::ImageClass::Storage { .. }, .. } =
                    module.types[v.ty].inner
                {
                    textures += 1;
                }
            }
            check(format!("{}: storage buffers", entry.name), buffers, STORAGE_BUFFERS);
            check(format!("{}: storage textures", entry.name), textures, STORAGE_TEXTURES);
            most_buffers = most_buffers.max(buffers);
            most_textures = most_textures.max(textures);
        }
        println!(
            "{name:7} private {private:5}  shared {shared:5}  function {largest:5}  \
             buffers {most_buffers}  textures {most_textures}"
        );
    }
    assert!(wrong.is_empty(), "over the limit:\n{}", wrong.join("\n"));
}
