//! Compiled GPU programs, made once and shared by every scene.
//!
//! Compiling all of them can take seconds in some browsers. Scenes only
//! differ in their buffers, so nothing here depends on a scene.

use std::cell::RefCell;
use std::collections::HashMap;

pub(crate) const COMMON: &str = include_str!("shaders/common.wgsl");

type Layout = (wgpu::BindGroupLayout, wgpu::PipelineLayout);

/// Keep one of these for as long as the device lives.
pub struct Shop {
    pub(crate) device: wgpu::Device,
    layouts: RefCell<HashMap<String, Layout>>,
    modules: RefCell<HashMap<String, wgpu::ShaderModule>>,
    computes: RefCell<HashMap<String, wgpu::ComputePipeline>>,
    renders: RefCell<HashMap<String, wgpu::RenderPipeline>>,
    rough: bool,
}

impl Shop {
    pub fn new(device: &wgpu::Device) -> Self {
        Self {
            device: device.clone(),
            layouts: Default::default(),
            modules: Default::default(),
            computes: Default::default(),
            renders: Default::default(),
            rough: false,
        }
    }

    /// For checks: rounds stored numbers toward zero, as some hardware does.
    pub fn rough(device: &wgpu::Device) -> Self {
        Self { rough: true, ..Self::new(device) }
    }

    /// A shader made of the shared definitions and these parts.
    pub(crate) fn module(&self, label: &str, parts: &[&str]) -> wgpu::ShaderModule {
        let mut all = self.modules.borrow_mut();
        let make = || {
            let mut source = [&[COMMON], parts].concat().join("\n");
            if self.rough {
                source = source.replace("ROUGH: bool = false", "ROUGH: bool = true");
            }
            self.device.create_shader_module(wgpu::ShaderModuleDescriptor {
                label: Some(label),
                source: wgpu::ShaderSource::Wgsl(source.into()),
            })
        };
        all.entry(label.into()).or_insert_with(make).clone()
    }

    pub(crate) fn layout(
        &self,
        label: &str,
        entries: &[wgpu::BindGroupLayoutEntry],
    ) -> wgpu::BindGroupLayout {
        let mut all = self.layouts.borrow_mut();
        let make = || {
            let group = self.device.create_bind_group_layout(&wgpu::BindGroupLayoutDescriptor {
                label: Some(label),
                entries,
            });
            let pipe = self.device.create_pipeline_layout(&wgpu::PipelineLayoutDescriptor {
                label: Some(label),
                bind_group_layouts: &[Some(&group)],
                immediate_size: 0,
            });
            (group, pipe)
        };
        all.entry(label.into()).or_insert_with(make).0.clone()
    }

    /// The pipeline for `entry`, whose bindings follow the layout called
    /// `layout`.
    pub(crate) fn compute(
        &self,
        module: &wgpu::ShaderModule,
        layout: &str,
        entry: &str,
    ) -> wgpu::ComputePipeline {
        let mut all = self.computes.borrow_mut();
        let make = || {
            self.device.create_compute_pipeline(&wgpu::ComputePipelineDescriptor {
                label: Some(entry),
                layout: Some(&self.layouts.borrow()[layout].1),
                module,
                entry_point: Some(entry),
                compilation_options: Default::default(),
                cache: None,
            })
        };
        all.entry(entry.into()).or_insert_with(make).clone()
    }

    pub(crate) fn render(
        &self,
        module: &wgpu::ShaderModule,
        layout: &str,
        [vs, fs]: [&str; 2],
        topology: wgpu::PrimitiveTopology,
        format: wgpu::TextureFormat,
        blend: Option<wgpu::BlendState>,
    ) -> wgpu::RenderPipeline {
        let mut all = self.renders.borrow_mut();
        let make = || {
            self.device.create_render_pipeline(&wgpu::RenderPipelineDescriptor {
                label: Some(fs),
                layout: Some(&self.layouts.borrow()[layout].1),
                vertex: wgpu::VertexState {
                    module,
                    entry_point: Some(vs),
                    compilation_options: Default::default(),
                    buffers: &[],
                },
                primitive: wgpu::PrimitiveState { topology, ..Default::default() },
                depth_stencil: None,
                multisample: Default::default(),
                fragment: Some(wgpu::FragmentState {
                    module,
                    entry_point: Some(fs),
                    compilation_options: Default::default(),
                    targets: &[Some(wgpu::ColorTargetState {
                        format,
                        blend,
                        write_mask: wgpu::ColorWrites::ALL,
                    })],
                }),
                multiview_mask: None,
                cache: None,
            })
        };
        all.entry(format!("{fs} {format:?}")).or_insert_with(make).clone()
    }
}
