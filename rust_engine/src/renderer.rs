//! Offscreen Vulkan-рендерер текстур и чанков.
//!
//! Рендерит слой земли (тайловую текстуру), квады клеток/чанков и
//! текстурированные спрайты в offscreen RGBA-изображение, которое Ruby
//! выводит в GTK/Cairo как image surface. Вся остальная логика (HUD, текст,
//! освещение, оверлеи, меню) остаётся на CPU. Если Vulkan недоступен,
//! `available()` возвращает false, а игра откатывается на прежний Cairo-путь.

use ash::{vk, Device, Entry, Instance};
use image::RgbaImage;
use rayon::prelude::*;
use std::collections::HashMap;
use std::ffi::{CStr, CString};
use std::ptr;
use std::sync::{Mutex, OnceLock};
use std::time::Instant;

const SPIRV_VERT: &[u8] = include_bytes!("../shaders/quad.vert.spv");
const SPIRV_FRAG: &[u8] = include_bytes!("../shaders/quad.frag.spv");
const INSTANCE_FLOATS: usize = 16;
const INSTANCE_BYTES: usize = INSTANCE_FLOATS * 4;
const INITIAL_INSTANCE_CAPACITY: usize = 4096;
const ATLAS_PADDING: u32 = 2;
const MAX_INSTANCE_DIMENSION: u32 = 4096;
// Uniform-блок экрана: size, night, до 8 источников света, рамка перегрева/замерзания
// и признак замерзания (vec4 каждый).
const MAX_LIGHTS: usize = 8;
const SCREEN_BYTES: usize = 16 + 16 + MAX_LIGHTS * 16 + 16 + 16;

fn spirv_words(bytes: &[u8]) -> Vec<u32> {
    bytes
        .chunks_exact(4)
        .map(|chunk| u32::from_le_bytes([chunk[0], chunk[1], chunk[2], chunk[3]]))
        .collect()
}

// Универсальная загрузка Vulkan loader для Linux/BSDD, macOS (MoltenVK) и Windows.
fn load_entry() -> Result<Entry, String> {
    let mut candidates: Vec<&str> = Vec::new();
    if cfg!(target_os = "windows") {
        candidates.extend(["vulkan-1.dll", "vulkan.dll"]);
    } else if cfg!(target_os = "macos") {
        candidates.extend([
            "libvulkan.1.dylib",
            "/usr/local/lib/libvulkan.1.dylib",
            "/opt/homebrew/lib/libvulkan.1.dylib",
            "libvulkan.dylib",
            "/usr/local/lib/libvulkan.dylib",
            "/opt/homebrew/lib/libvulkan.dylib",
        ]);
    } else {
        candidates.extend(["libvulkan.so.1", "libvulkan.so"]);
    }
    let mut last_error = None;
    for candidate in candidates {
        match unsafe { Entry::load_from(candidate) } {
            Ok(entry) => return Ok(entry),
            Err(error) => last_error = Some(error),
        }
    }
    match last_error {
        Some(error) => Err(format!("Vulkan loader not found: {error}")),
        None => Err("Vulkan loader not found".to_owned()),
    }
}

fn device_color_format_supported(instance: &Instance, device: vk::PhysicalDevice) -> bool {
    let properties = unsafe { instance.get_physical_device_format_properties(device, vk::Format::B8G8R8A8_UNORM) };
    properties
        .optimal_tiling_features
        .contains(vk::FormatFeatureFlags::COLOR_ATTACHMENT)
}

fn result_err(context: &str, result: vk::Result) -> String {
    format!("{context}: Vulkan error {}", result.as_raw())
}

fn find_memory_type(
    properties: &vk::PhysicalDeviceMemoryProperties,
    type_filter: u32,
    flags: vk::MemoryPropertyFlags,
) -> Result<u32, String> {
    (0..properties.memory_type_count)
        .find(|&index| {
            type_filter & (1 << index) != 0
                && properties.memory_types[index as usize].property_flags.contains(flags)
        })
        .ok_or_else(|| "не найден подходящий тип памяти Vulkan".to_owned())
}

#[derive(Clone, Copy, Default)]
pub struct Stats {
    pub frame_ms: f64,
    pub instances: usize,
    pub width: u32,
    pub height: u32,
}

pub struct Renderer {
    entry: Option<Entry>,
    instance: Option<Instance>,
    physical_device: vk::PhysicalDevice,
    device: Option<Device>,
    queue: vk::Queue,
    queue_family: u32,
    mem_props: vk::PhysicalDeviceMemoryProperties,
    max_dimension: u32,

    command_pool: vk::CommandPool,
    command_buffer: vk::CommandBuffer,
    fence: vk::Fence,

    width: u32,
    height: u32,

    render_pass: vk::RenderPass,
    pipeline_layout: vk::PipelineLayout,
    pipeline: vk::Pipeline,
    descriptor_layout: vk::DescriptorSetLayout,
    descriptor_pool: vk::DescriptorPool,
    set_ground: vk::DescriptorSet,
    set_atlas: vk::DescriptorSet,
    sampler_ground: vk::Sampler,
    sampler_atlas: vk::Sampler,

    screen_buffer: vk::Buffer,
    screen_memory: vk::DeviceMemory,
    screen_mapped: *mut u8,
    night: [f32; 4],
    lights: Vec<[f32; 4]>,
    // Uniform экрана перезаписывается только когда меняются размеры окна,
    // параметры ночного освещения или эффекта перегрева/замерзания.
    screen_dirty: bool,
    // Эффект перегрева/замерзания: rgb цвета рамки и сила 0..1.
    vignette: [f32; 4],
    // x — 1.0 для замерзания (шипы рамки ещё и сверху).
    frost: [f32; 4],
    // Пикселей кадра на точку интерфейса: во столько раз крупнее рамка эффекта.
    ui_scale: f32,

    color_image: vk::Image,
    color_memory: vk::DeviceMemory,
    color_view: vk::ImageView,
    framebuffer: vk::Framebuffer,
    staging_buffer: vk::Buffer,
    staging_memory: vk::DeviceMemory,
    staging_mapped: *mut u8,
    staging_size: u64,

    ground_image: vk::Image,
    ground_memory: vk::DeviceMemory,
    ground_view: vk::ImageView,
    atlas_image: vk::Image,
    atlas_memory: vk::DeviceMemory,
    atlas_view: vk::ImageView,
    atlas_regions: HashMap<String, [f32; 4]>,
    white_uv: [f32; 4],

    instance_buffer: vk::Buffer,
    instance_memory: vk::DeviceMemory,
    instance_mapped: *mut u8,
    instance_capacity: usize,

    frame_ms: f64,
    last_instances: usize,
    frames: u64,
}

// Renderer используется только под глобальным мьютексом из одного потока Ruby.
unsafe impl Send for Renderer {}

impl Renderer {
    pub fn available() -> bool {
        static AVAILABLE: OnceLock<bool> = OnceLock::new();
        *AVAILABLE.get_or_init(|| load_entry().is_ok())
    }

    pub fn create(
    width: u32,
    height: u32,
    ground_path: &str,
    sprites: &[(String, String)],
) -> Result<Self, String> {
    let width = width.clamp(16, 8192);
    let height = height.clamp(16, 8192);
    let entry = load_entry()?;
    let app_name = CStr::from_bytes_with_nul(b"survive\0").expect("static CStr");
    let app_info = vk::ApplicationInfo::default()
        .application_name(app_name)
        .engine_name(app_name)
        .api_version(vk::make_api_version(0, 1, 0, 0));
    let instance_info = vk::InstanceCreateInfo::default().application_info(&app_info);
    let instance = unsafe { entry.create_instance(&instance_info, None) }
        .map_err(|error| result_err("create_instance", error))?;

    let devices = unsafe { instance.enumerate_physical_devices() }
        .map_err(|error| result_err("enumerate_physical_devices", error))?;
    // Выбор адаптера без привязки к вендору (NVIDIA/AMD/Intel/Apple/llvmpipe):
    // сначала тип устройства (дискретная > встроенная > виртуальная > CPU),
    // затем объём локальной видеопамяти. Неподходящие устройства пропускаются.
    let mut chosen: Option<((u8, u64), vk::PhysicalDevice, u32, vk::PhysicalDeviceProperties)> = None;
    for device in devices {
        let properties = unsafe { instance.get_physical_device_properties(device) };
        let families = unsafe { instance.get_physical_device_queue_family_properties(device) };
        let Some(queue_family) = families
            .iter()
            .position(|family| family.queue_flags.contains(vk::QueueFlags::GRAPHICS))
        else {
            continue;
        };
        if !device_color_format_supported(&instance, device) {
            continue;
        }
        let memory = unsafe { instance.get_physical_device_memory_properties(device) };
        let local_memory = (0..memory.memory_heap_count)
            .filter(|&index| memory.memory_heaps[index as usize].flags.contains(vk::MemoryHeapFlags::DEVICE_LOCAL))
            .map(|index| memory.memory_heaps[index as usize].size)
            .max()
            .unwrap_or(0);
        let type_rank = match properties.device_type {
            vk::PhysicalDeviceType::DISCRETE_GPU => 3,
            vk::PhysicalDeviceType::INTEGRATED_GPU => 2,
            vk::PhysicalDeviceType::VIRTUAL_GPU => 1,
            _ => 0,
        };
        let score = (type_rank, local_memory);
        if chosen.as_ref().is_none_or(|(best, ..)| score > *best) {
            chosen = Some((score, device, queue_family as u32, properties));
        }
    }
    let (_, physical_device, queue_family, properties) =
        chosen.ok_or_else(|| "не найдено подходящее Vulkan-устройство (графика + формат BGRA8)".to_owned())?;
    let priorities = [1.0f32];
    let queue_infos = [vk::DeviceQueueCreateInfo::default()
        .queue_family_index(queue_family)
        .queue_priorities(&priorities)];
    let device_info = vk::DeviceCreateInfo::default().queue_create_infos(&queue_infos);
    let device = unsafe { instance.create_device(physical_device, &device_info, None) }
        .map_err(|error| result_err("create_device", error))?;
    let queue = unsafe { device.get_device_queue(queue_family, 0) };
    let mem_props = unsafe { instance.get_physical_device_memory_properties(physical_device) };

    let mut renderer = Self {
        entry: Some(entry),
        instance: Some(instance),
        physical_device,
        device: Some(device),
        queue,
        queue_family,
        mem_props,
        max_dimension: properties.limits.max_image_dimension2_d.clamp(256, MAX_INSTANCE_DIMENSION),
        command_pool: vk::CommandPool::null(),
        command_buffer: vk::CommandBuffer::null(),
        fence: vk::Fence::null(),
        width,
        height,
        render_pass: vk::RenderPass::null(),
        pipeline_layout: vk::PipelineLayout::null(),
        pipeline: vk::Pipeline::null(),
        descriptor_layout: vk::DescriptorSetLayout::null(),
        descriptor_pool: vk::DescriptorPool::null(),
        set_ground: vk::DescriptorSet::null(),
        set_atlas: vk::DescriptorSet::null(),
        sampler_ground: vk::Sampler::null(),
        sampler_atlas: vk::Sampler::null(),
        screen_buffer: vk::Buffer::null(),
        screen_memory: vk::DeviceMemory::null(),
        screen_mapped: ptr::null_mut(),
        night: [0.0; 4],
        lights: Vec::new(),
        screen_dirty: false,
        vignette: [0.0; 4],
        frost: [0.0; 4],
        ui_scale: 1.0,
        color_image: vk::Image::null(),
        color_memory: vk::DeviceMemory::null(),
        color_view: vk::ImageView::null(),
        framebuffer: vk::Framebuffer::null(),
        staging_buffer: vk::Buffer::null(),
        staging_memory: vk::DeviceMemory::null(),
        staging_mapped: ptr::null_mut(),
        staging_size: 0,
        ground_image: vk::Image::null(),
        ground_memory: vk::DeviceMemory::null(),
        ground_view: vk::ImageView::null(),
        atlas_image: vk::Image::null(),
        atlas_memory: vk::DeviceMemory::null(),
        atlas_view: vk::ImageView::null(),
        atlas_regions: HashMap::new(),
        white_uv: [0.0; 4],
        instance_buffer: vk::Buffer::null(),
        instance_memory: vk::DeviceMemory::null(),
        instance_mapped: ptr::null_mut(),
        instance_capacity: 0,
        frame_ms: 0.0,
        last_instances: 0,
        frames: 0,
    };

    renderer.init_commands()?;
    renderer.init_samplers()?;
    renderer.init_descriptors()?;
    renderer.init_screen_buffer()?;
    renderer.init_render_pass()?;
    renderer.init_pipeline()?;
    renderer.init_size_resources()?;
    renderer.init_textures(ground_path, sprites)?;
    renderer.ensure_instance_capacity(INITIAL_INSTANCE_CAPACITY)?;
    Ok(renderer)
}

fn device(&self) -> &Device {
    self.device.as_ref().expect("device initialized")
}

fn instance(&self) -> &Instance {
    self.instance.as_ref().expect("instance initialized")
}

fn init_commands(&mut self) -> Result<(), String> {
    let device = self.device.as_ref().expect("device initialized");
    let pool_info = vk::CommandPoolCreateInfo::default()
        .queue_family_index(self.queue_family)
        .flags(vk::CommandPoolCreateFlags::RESET_COMMAND_BUFFER);
    self.command_pool = unsafe { device.create_command_pool(&pool_info, None) }
        .map_err(|error| result_err("create_command_pool", error))?;
    let alloc_info = vk::CommandBufferAllocateInfo::default()
        .command_pool(self.command_pool)
        .level(vk::CommandBufferLevel::PRIMARY)
        .command_buffer_count(1);
    let buffers = unsafe { device.allocate_command_buffers(&alloc_info) }
        .map_err(|error| result_err("allocate_command_buffers", error))?;
    self.command_buffer = buffers[0];
    let fence_info = vk::FenceCreateInfo::default().flags(vk::FenceCreateFlags::SIGNALED);
    self.fence = unsafe { device.create_fence(&fence_info, None) }
        .map_err(|error| result_err("create_fence", error))?;
    Ok(())
}

fn init_samplers(&mut self) -> Result<(), String> {
    let device = self.device.as_ref().expect("device initialized");
    let base = vk::SamplerCreateInfo::default()
        .mag_filter(vk::Filter::LINEAR)
        .min_filter(vk::Filter::LINEAR)
        .mipmap_mode(vk::SamplerMipmapMode::LINEAR)
        .address_mode_w(vk::SamplerAddressMode::CLAMP_TO_EDGE)
        .max_lod(0.0);
    let ground_info = base
        .address_mode_u(vk::SamplerAddressMode::REPEAT)
        .address_mode_v(vk::SamplerAddressMode::REPEAT);
    self.sampler_ground = unsafe { device.create_sampler(&ground_info, None) }
        .map_err(|error| result_err("create_sampler(ground)", error))?;
    let atlas_info = base
        .address_mode_u(vk::SamplerAddressMode::CLAMP_TO_EDGE)
        .address_mode_v(vk::SamplerAddressMode::CLAMP_TO_EDGE);
    self.sampler_atlas = unsafe { device.create_sampler(&atlas_info, None) }
        .map_err(|error| result_err("create_sampler(atlas)", error))?;
    Ok(())
}

fn init_descriptors(&mut self) -> Result<(), String> {
    let device = self.device.as_ref().expect("device initialized");
    let bindings = [
        vk::DescriptorSetLayoutBinding::default()
            .binding(0)
            .descriptor_type(vk::DescriptorType::SAMPLED_IMAGE)
            .descriptor_count(1)
            .stage_flags(vk::ShaderStageFlags::FRAGMENT),
        vk::DescriptorSetLayoutBinding::default()
            .binding(1)
            .descriptor_type(vk::DescriptorType::SAMPLER)
            .descriptor_count(1)
            .stage_flags(vk::ShaderStageFlags::FRAGMENT),
        vk::DescriptorSetLayoutBinding::default()
            .binding(2)
            .descriptor_type(vk::DescriptorType::UNIFORM_BUFFER)
            .descriptor_count(1)
            .stage_flags(vk::ShaderStageFlags::VERTEX),
    ];
    let layout_info = vk::DescriptorSetLayoutCreateInfo::default().bindings(&bindings);
    self.descriptor_layout = unsafe { device.create_descriptor_set_layout(&layout_info, None) }
        .map_err(|error| result_err("create_descriptor_set_layout", error))?;
    let pool_sizes = [
        vk::DescriptorPoolSize::default()
            .ty(vk::DescriptorType::SAMPLED_IMAGE)
            .descriptor_count(2),
        vk::DescriptorPoolSize::default()
            .ty(vk::DescriptorType::SAMPLER)
            .descriptor_count(2),
        vk::DescriptorPoolSize::default()
            .ty(vk::DescriptorType::UNIFORM_BUFFER)
            .descriptor_count(2),
    ];
    let pool_info = vk::DescriptorPoolCreateInfo::default()
        .max_sets(2)
        .pool_sizes(&pool_sizes);
    self.descriptor_pool = unsafe { device.create_descriptor_pool(&pool_info, None) }
        .map_err(|error| result_err("create_descriptor_pool", error))?;
    let layouts = [self.descriptor_layout, self.descriptor_layout];
    let alloc_info = vk::DescriptorSetAllocateInfo::default()
        .descriptor_pool(self.descriptor_pool)
        .set_layouts(&layouts);
    let sets = unsafe { device.allocate_descriptor_sets(&alloc_info) }
        .map_err(|error| result_err("allocate_descriptor_sets", error))?;
    self.set_ground = sets[0];
    self.set_atlas = sets[1];
    Ok(())
}

fn init_screen_buffer(&mut self) -> Result<(), String> {
    let (buffer, memory, mapped) =
        self.create_host_buffer(SCREEN_BYTES as u64, vk::BufferUsageFlags::UNIFORM_BUFFER)?;
    self.screen_buffer = buffer;
    self.screen_memory = memory;
    self.screen_mapped = mapped;
    self.write_screen_uniforms();
    Ok(())
}

// Пишет uniform-блок целиком: размер окна, параметры ночи и источники света.
fn write_screen_uniforms(&mut self) {
    self.screen_dirty = false;
    if self.screen_mapped.is_null() {
        return;
    }
    let mut values = [0.0f32; SCREEN_BYTES / 4];
    values[0] = self.width as f32;
    values[1] = self.height as f32;
    values[2] = self.lights.len() as f32;
    values[4..8].copy_from_slice(&self.night);
    for (index, light) in self.lights.iter().enumerate() {
        let base = 8 + index * 4;
        values[base..base + 4].copy_from_slice(light);
    }
    values[40..44].copy_from_slice(&self.vignette);
    values[44..48].copy_from_slice(&self.frost);
    values[45] = self.ui_scale;
    let bytes = unsafe { std::slice::from_raw_parts_mut(self.screen_mapped, SCREEN_BYTES) };
    for (index, value) in values.iter().enumerate() {
        bytes[index * 4..index * 4 + 4].copy_from_slice(&value.to_le_bytes());
    }
}

// Ночное освещение для GPU: цвет ночи, сила затемнения и круги света
// (x, y, радиус в пикселях экрана) — шейдер растворяет темноту вокруг них.
// Повторная отправка тех же параметров ничего не делает: uniform остаётся
// актуальным, пока свет действительно не изменится.
pub fn set_night(&mut self, night: [f32; 3], darkness: f32, lights: &[[f32; 4]]) {
    let incoming = [
        night[0].clamp(0.0, 1.0),
        night[1].clamp(0.0, 1.0),
        night[2].clamp(0.0, 1.0),
        darkness.clamp(0.0, 1.0),
    ];
    let count = lights.len().min(MAX_LIGHTS);
    let unchanged = self.night == incoming
        && self.lights.len() == count
        && self.lights.iter().zip(lights.iter()).all(|(current, light)| {
            current[0] == light[0]
                && current[1] == light[1]
                && current[2] == light[2].max(1.0)
        });
    if unchanged {
        return;
    }
    self.night = incoming;
    self.lights.clear();
    for light in lights.iter().take(MAX_LIGHTS) {
        self.lights.push([light[0], light[1], light[2].max(1.0), 0.0]);
    }
    self.screen_dirty = true;
}

// Эффект перегрева/замерзания рисуется в шейдере без геометрии на CPU:
// цвет рамки (0..1), сила 0..1 и признак замерзания (шипы ещё и сверху).
// Повторная отправка тех же значений uniform не переписывает.
pub fn set_vignette(&mut self, color: [f32; 3], alpha: f32, frost: bool) {
    let incoming = [
        color[0].clamp(0.0, 1.0),
        color[1].clamp(0.0, 1.0),
        color[2].clamp(0.0, 1.0),
        alpha.clamp(0.0, 1.0),
    ];
    let incoming_frost = [if frost { 1.0 } else { 0.0 }, 0.0, 0.0, 0.0];
    if self.vignette == incoming && self.frost == incoming_frost {
        return;
    }
    self.vignette = incoming;
    self.frost = incoming_frost;
    self.screen_dirty = true;
}

// Размеры рамки заданы в точках интерфейса; масштаб меньше 1 не бывает.
pub fn set_ui_scale(&mut self, scale: f32) {
    let scale = scale.max(1.0);
    if self.ui_scale != scale {
        self.ui_scale = scale;
        self.screen_dirty = true;
    }
}

fn init_render_pass(&mut self) -> Result<(), String> {
    let device = self.device.as_ref().expect("device initialized");
    let attachment = vk::AttachmentDescription::default()
        .format(vk::Format::B8G8R8A8_UNORM)
        .samples(vk::SampleCountFlags::TYPE_1)
        .load_op(vk::AttachmentLoadOp::CLEAR)
        .store_op(vk::AttachmentStoreOp::STORE)
        .stencil_load_op(vk::AttachmentLoadOp::DONT_CARE)
        .stencil_store_op(vk::AttachmentStoreOp::DONT_CARE)
        .initial_layout(vk::ImageLayout::UNDEFINED)
        .final_layout(vk::ImageLayout::TRANSFER_SRC_OPTIMAL);
    let color_ref = [vk::AttachmentReference {
        attachment: 0,
        layout: vk::ImageLayout::COLOR_ATTACHMENT_OPTIMAL,
    }];
    let subpass = vk::SubpassDescription::default()
        .pipeline_bind_point(vk::PipelineBindPoint::GRAPHICS)
        .color_attachments(&color_ref);
    let dependency = vk::SubpassDependency::default()
        .src_subpass(vk::SUBPASS_EXTERNAL)
        .dst_subpass(0)
        .src_stage_mask(vk::PipelineStageFlags::COLOR_ATTACHMENT_OUTPUT)
        .dst_stage_mask(vk::PipelineStageFlags::COLOR_ATTACHMENT_OUTPUT)
        .src_access_mask(vk::AccessFlags::empty())
        .dst_access_mask(vk::AccessFlags::COLOR_ATTACHMENT_WRITE);
    let attachments = [attachment];
    let subpasses = [subpass];
    let dependencies = [dependency];
    let info = vk::RenderPassCreateInfo::default()
        .attachments(&attachments)
        .subpasses(&subpasses)
        .dependencies(&dependencies);
    self.render_pass = unsafe { device.create_render_pass(&info, None) }
        .map_err(|error| result_err("create_render_pass", error))?;
    Ok(())
}

fn init_pipeline(&mut self) -> Result<(), String> {
    let device = self.device.as_ref().expect("device initialized");
    let vert_words = spirv_words(SPIRV_VERT);
    let frag_words = spirv_words(SPIRV_FRAG);
    let vert_info = vk::ShaderModuleCreateInfo::default().code(&vert_words);
    let vert_module = unsafe { device.create_shader_module(&vert_info, None) }
        .map_err(|error| result_err("create_shader_module(vert)", error))?;
    let frag_info = vk::ShaderModuleCreateInfo::default().code(&frag_words);
    let frag_module = match unsafe { device.create_shader_module(&frag_info, None) } {
        Ok(module) => module,
        Err(error) => {
            unsafe { device.destroy_shader_module(vert_module, None) };
            return Err(result_err("create_shader_module(frag)", error));
        }
    };
    let vs_name = CString::new("vs_main").expect("static CString");
    let fs_name = CString::new("fs_main").expect("static CString");
    let stages = [
        vk::PipelineShaderStageCreateInfo::default()
            .stage(vk::ShaderStageFlags::VERTEX)
            .module(vert_module)
            .name(&vs_name),
        vk::PipelineShaderStageCreateInfo::default()
            .stage(vk::ShaderStageFlags::FRAGMENT)
            .module(frag_module)
            .name(&fs_name),
    ];
    let bindings = [vk::VertexInputBindingDescription {
        binding: 0,
        stride: INSTANCE_BYTES as u32,
        input_rate: vk::VertexInputRate::INSTANCE,
    }];
    let attributes = [
        vk::VertexInputAttributeDescription {
            location: 0,
            binding: 0,
            format: vk::Format::R32G32B32A32_SFLOAT,
            offset: 0,
        },
        vk::VertexInputAttributeDescription {
            location: 1,
            binding: 0,
            format: vk::Format::R32G32B32A32_SFLOAT,
            offset: 16,
        },
        vk::VertexInputAttributeDescription {
            location: 2,
            binding: 0,
            format: vk::Format::R32G32B32A32_SFLOAT,
            offset: 32,
        },
        vk::VertexInputAttributeDescription {
            location: 3,
            binding: 0,
            format: vk::Format::R32_SFLOAT,
            offset: 48,
        },
        // shadow: x, y — сдвиг верхней кромки тени (силуэта), z — признак тени.
        vk::VertexInputAttributeDescription {
            location: 4,
            binding: 0,
            format: vk::Format::R32G32B32_SFLOAT,
            offset: 52,
        },
    ];
    let vertex_input = vk::PipelineVertexInputStateCreateInfo::default()
        .vertex_binding_descriptions(&bindings)
        .vertex_attribute_descriptions(&attributes);
    let input_assembly = vk::PipelineInputAssemblyStateCreateInfo::default()
        .topology(vk::PrimitiveTopology::TRIANGLE_LIST);
    let viewport_state = vk::PipelineViewportStateCreateInfo::default()
        .viewport_count(1)
        .scissor_count(1);
    let rasterization = vk::PipelineRasterizationStateCreateInfo::default()
        .polygon_mode(vk::PolygonMode::FILL)
        .cull_mode(vk::CullModeFlags::NONE)
        .front_face(vk::FrontFace::COUNTER_CLOCKWISE)
        .line_width(1.0);
    let multisample = vk::PipelineMultisampleStateCreateInfo::default()
        .rasterization_samples(vk::SampleCountFlags::TYPE_1);
    let blend_attachment = vk::PipelineColorBlendAttachmentState::default()
        .blend_enable(true)
        .src_color_blend_factor(vk::BlendFactor::SRC_ALPHA)
        .dst_color_blend_factor(vk::BlendFactor::ONE_MINUS_SRC_ALPHA)
        .color_blend_op(vk::BlendOp::ADD)
        .src_alpha_blend_factor(vk::BlendFactor::ONE)
        .dst_alpha_blend_factor(vk::BlendFactor::ONE_MINUS_SRC_ALPHA)
        .alpha_blend_op(vk::BlendOp::ADD)
        .color_write_mask(vk::ColorComponentFlags::RGBA);
    let blend_attachments = [blend_attachment];
    let color_blend = vk::PipelineColorBlendStateCreateInfo::default().attachments(&blend_attachments);
    let dynamic_states = [vk::DynamicState::VIEWPORT, vk::DynamicState::SCISSOR];
    let dynamic_state = vk::PipelineDynamicStateCreateInfo::default().dynamic_states(&dynamic_states);
    let layouts = [self.descriptor_layout];
    let layout_info = vk::PipelineLayoutCreateInfo::default().set_layouts(&layouts);
    self.pipeline_layout = unsafe { device.create_pipeline_layout(&layout_info, None) }
        .map_err(|error| result_err("create_pipeline_layout", error))?;
    let pipeline_info = vk::GraphicsPipelineCreateInfo::default()
        .stages(&stages)
        .vertex_input_state(&vertex_input)
        .input_assembly_state(&input_assembly)
        .viewport_state(&viewport_state)
        .rasterization_state(&rasterization)
        .multisample_state(&multisample)
        .color_blend_state(&color_blend)
        .dynamic_state(&dynamic_state)
        .layout(self.pipeline_layout)
        .render_pass(self.render_pass)
        .subpass(0);
    let pipelines = unsafe {
        device.create_graphics_pipelines(vk::PipelineCache::null(), &[pipeline_info], None)
    };
    unsafe {
        device.destroy_shader_module(vert_module, None);
        device.destroy_shader_module(frag_module, None);
    }
    let pipelines = pipelines.map_err(|(_, error)| result_err("create_graphics_pipelines", error))?;
    self.pipeline = pipelines[0];
    Ok(())
}

fn create_host_buffer(
    &self,
    size: u64,
    usage: vk::BufferUsageFlags,
) -> Result<(vk::Buffer, vk::DeviceMemory, *mut u8), String> {
    let device = self.device();
    let buffer_info = vk::BufferCreateInfo::default()
        .size(size)
        .usage(usage)
        .sharing_mode(vk::SharingMode::EXCLUSIVE);
    let buffer = unsafe { device.create_buffer(&buffer_info, None) }
        .map_err(|error| result_err("create_buffer", error))?;
    let requirements = unsafe { device.get_buffer_memory_requirements(buffer) };
    // Кэшируемая host-память ускоряет чтение кадра на CPU (readback в Cairo).
    let memory_type = find_memory_type(
        &self.mem_props,
        requirements.memory_type_bits,
        vk::MemoryPropertyFlags::HOST_VISIBLE
            | vk::MemoryPropertyFlags::HOST_COHERENT
            | vk::MemoryPropertyFlags::HOST_CACHED,
    )
    .or_else(|_| {
        find_memory_type(
            &self.mem_props,
            requirements.memory_type_bits,
            vk::MemoryPropertyFlags::HOST_VISIBLE | vk::MemoryPropertyFlags::HOST_COHERENT,
        )
    });
    let memory_type = match memory_type {
        Ok(memory_type) => memory_type,
        Err(error) => {
            unsafe { device.destroy_buffer(buffer, None) };
            return Err(error);
        }
    };
    let alloc_info = vk::MemoryAllocateInfo::default()
        .allocation_size(requirements.size)
        .memory_type_index(memory_type);
    let memory = match unsafe { device.allocate_memory(&alloc_info, None) } {
        Ok(memory) => memory,
        Err(error) => {
            unsafe { device.destroy_buffer(buffer, None) };
            return Err(result_err("allocate_memory(buffer)", error));
        }
    };
    if let Err(error) = unsafe { device.bind_buffer_memory(buffer, memory, 0) } {
        unsafe {
            device.free_memory(memory, None);
            device.destroy_buffer(buffer, None);
        }
        return Err(result_err("bind_buffer_memory", error));
    }
    let mapped = match unsafe {
        device.map_memory(memory, 0, requirements.size, vk::MemoryMapFlags::empty())
    } {
        Ok(pointer) => pointer as *mut u8,
        Err(error) => {
            unsafe {
                device.free_memory(memory, None);
                device.destroy_buffer(buffer, None);
            }
            return Err(result_err("map_memory(buffer)", error));
        }
    };
    Ok((buffer, memory, mapped))
}

fn create_image(
    &self,
    width: u32,
    height: u32,
    format: vk::Format,
    usage: vk::ImageUsageFlags,
) -> Result<(vk::Image, vk::DeviceMemory), String> {
    let device = self.device();
    let info = vk::ImageCreateInfo::default()
        .image_type(vk::ImageType::TYPE_2D)
        .format(format)
        .extent(vk::Extent3D {
            width,
            height,
            depth: 1,
        })
        .mip_levels(1)
        .array_layers(1)
        .samples(vk::SampleCountFlags::TYPE_1)
        .tiling(vk::ImageTiling::OPTIMAL)
        .usage(usage)
        .sharing_mode(vk::SharingMode::EXCLUSIVE)
        .initial_layout(vk::ImageLayout::UNDEFINED);
    let image = match unsafe { device.create_image(&info, None) } {
        Ok(image) => image,
        Err(error) => return Err(result_err("create_image", error)),
    };
    let requirements = unsafe { device.get_image_memory_requirements(image) };
    let memory_type = match find_memory_type(
        &self.mem_props,
        requirements.memory_type_bits,
        vk::MemoryPropertyFlags::DEVICE_LOCAL,
    ) {
        Ok(memory_type) => memory_type,
        Err(error) => {
            unsafe { device.destroy_image(image, None) };
            return Err(error);
        }
    };
    let alloc_info = vk::MemoryAllocateInfo::default()
        .allocation_size(requirements.size)
        .memory_type_index(memory_type);
    let memory = match unsafe { device.allocate_memory(&alloc_info, None) } {
        Ok(memory) => memory,
        Err(error) => {
            unsafe { device.destroy_image(image, None) };
            return Err(result_err("allocate_memory(image)", error));
        }
    };
    if let Err(error) = unsafe { device.bind_image_memory(image, memory, 0) } {
        unsafe {
            device.free_memory(memory, None);
            device.destroy_image(image, None);
        }
        return Err(result_err("bind_image_memory", error));
    }
    Ok((image, memory))
}

fn init_size_resources(&mut self) -> Result<(), String> {
    let device = self.device.as_ref().expect("device initialized");
    let (image, memory) = self.create_image(
        self.width,
        self.height,
        vk::Format::B8G8R8A8_UNORM,
        vk::ImageUsageFlags::COLOR_ATTACHMENT | vk::ImageUsageFlags::TRANSFER_SRC,
    )?;
    self.color_image = image;
    self.color_memory = memory;
    let view_info = vk::ImageViewCreateInfo::default()
        .image(image)
        .view_type(vk::ImageViewType::TYPE_2D)
        .format(vk::Format::B8G8R8A8_UNORM)
        .subresource_range(vk::ImageSubresourceRange {
            aspect_mask: vk::ImageAspectFlags::COLOR,
            base_mip_level: 0,
            level_count: 1,
            base_array_layer: 0,
            layer_count: 1,
        });
    self.color_view = unsafe { device.create_image_view(&view_info, None) }
        .map_err(|error| result_err("create_image_view(color)", error))?;
    let fb_attachments = [self.color_view];
    let fb_info = vk::FramebufferCreateInfo::default()
        .render_pass(self.render_pass)
        .attachments(&fb_attachments)
        .width(self.width)
        .height(self.height)
        .layers(1);
    self.framebuffer = unsafe { device.create_framebuffer(&fb_info, None) }
        .map_err(|error| result_err("create_framebuffer", error))?;
    let staging_size = u64::from(self.width) * u64::from(self.height) * 4;
    let (buffer, memory, mapped) =
        self.create_host_buffer(staging_size, vk::BufferUsageFlags::TRANSFER_DST)?;
    self.staging_buffer = buffer;
    self.staging_memory = memory;
    self.staging_mapped = mapped;
    self.staging_size = staging_size;
    Ok(())
}

fn init_textures(&mut self, ground_path: &str, sprites: &[(String, String)]) -> Result<(), String> {
    let ground = image::open(ground_path)
        .map_err(|error| format!("не удалось загрузить текстуру земли {ground_path}: {error}"))?
        .to_rgba8();
    let (image, memory, view) = self.upload_texture(&ground)?;
    self.ground_image = image;
    self.ground_memory = memory;
    self.ground_view = view;
    let (atlas, regions, white_uv) = build_atlas(sprites, self.max_dimension)?;
    let (image, memory, view) = self.upload_texture(&atlas)?;
    self.atlas_image = image;
    self.atlas_memory = memory;
    self.atlas_view = view;
    self.atlas_regions = regions;
    self.white_uv = white_uv;
    self.update_descriptors()
}

fn upload_texture(&mut self, rgba: &RgbaImage) -> Result<(vk::Image, vk::DeviceMemory, vk::ImageView), String> {
    let (width, height) = rgba.dimensions();
    let (image, memory) = self.create_image(
        width.max(1),
        height.max(1),
        vk::Format::R8G8B8A8_UNORM,
        vk::ImageUsageFlags::TRANSFER_DST | vk::ImageUsageFlags::SAMPLED,
    )?;
    let size = u64::from(width) * u64::from(height) * 4;
    let (staging_buffer, staging_memory, staging_mapped) = match self
        .create_host_buffer(size, vk::BufferUsageFlags::TRANSFER_SRC)
    {
        Ok(staging) => staging,
        Err(error) => {
            let device = self.device();
            unsafe {
                device.destroy_image(image, None);
                device.free_memory(memory, None);
            }
            return Err(error);
        }
    };
    unsafe {
        ptr::copy_nonoverlapping(rgba.as_raw().as_ptr(), staging_mapped, size as usize);
    }
    let device = self.device();
    let record_result = (|| -> Result<(), String> {
        unsafe {
            device
                .reset_command_buffer(self.command_buffer, vk::CommandBufferResetFlags::empty())
                .map_err(|error| result_err("reset_command_buffer", error))?;
            let begin = vk::CommandBufferBeginInfo::default()
                .flags(vk::CommandBufferUsageFlags::ONE_TIME_SUBMIT);
            device
                .begin_command_buffer(self.command_buffer, &begin)
                .map_err(|error| result_err("begin_command_buffer", error))?;
            let range = vk::ImageSubresourceRange {
                aspect_mask: vk::ImageAspectFlags::COLOR,
                base_mip_level: 0,
                level_count: 1,
                base_array_layer: 0,
                layer_count: 1,
            };
            let to_transfer = vk::ImageMemoryBarrier::default()
                .src_access_mask(vk::AccessFlags::empty())
                .dst_access_mask(vk::AccessFlags::TRANSFER_WRITE)
                .old_layout(vk::ImageLayout::UNDEFINED)
                .new_layout(vk::ImageLayout::TRANSFER_DST_OPTIMAL)
                .src_queue_family_index(vk::QUEUE_FAMILY_IGNORED)
                .dst_queue_family_index(vk::QUEUE_FAMILY_IGNORED)
                .image(image)
                .subresource_range(range);
            device.cmd_pipeline_barrier(
                self.command_buffer,
                vk::PipelineStageFlags::TOP_OF_PIPE,
                vk::PipelineStageFlags::TRANSFER,
                vk::DependencyFlags::empty(),
                &[],
                &[],
                &[to_transfer],
            );
            let region = vk::BufferImageCopy::default()
                .buffer_offset(0)
                .buffer_row_length(0)
                .buffer_image_height(0)
                .image_subresource(vk::ImageSubresourceLayers {
                    aspect_mask: vk::ImageAspectFlags::COLOR,
                    mip_level: 0,
                    base_array_layer: 0,
                    layer_count: 1,
                })
                .image_offset(vk::Offset3D { x: 0, y: 0, z: 0 })
                .image_extent(vk::Extent3D { width, height, depth: 1 });
            device.cmd_copy_buffer_to_image(
                self.command_buffer,
                staging_buffer,
                image,
                vk::ImageLayout::TRANSFER_DST_OPTIMAL,
                &[region],
            );
            let to_shader = vk::ImageMemoryBarrier::default()
                .src_access_mask(vk::AccessFlags::TRANSFER_WRITE)
                .dst_access_mask(vk::AccessFlags::SHADER_READ)
                .old_layout(vk::ImageLayout::TRANSFER_DST_OPTIMAL)
                .new_layout(vk::ImageLayout::SHADER_READ_ONLY_OPTIMAL)
                .src_queue_family_index(vk::QUEUE_FAMILY_IGNORED)
                .dst_queue_family_index(vk::QUEUE_FAMILY_IGNORED)
                .image(image)
                .subresource_range(range);
            device.cmd_pipeline_barrier(
                self.command_buffer,
                vk::PipelineStageFlags::TRANSFER,
                vk::PipelineStageFlags::FRAGMENT_SHADER,
                vk::DependencyFlags::empty(),
                &[],
                &[],
                &[to_shader],
            );
            device
                .end_command_buffer(self.command_buffer)
                .map_err(|error| result_err("end_command_buffer", error))?;
            let submit_buffers = [self.command_buffer];
            let submit = [vk::SubmitInfo::default().command_buffers(&submit_buffers)];
            device
                .queue_submit(self.queue, &submit, vk::Fence::null())
                .map_err(|error| result_err("queue_submit", error))?;
            device
                .queue_wait_idle(self.queue)
                .map_err(|error| result_err("queue_wait_idle", error))?;
        }
        Ok(())
    })();
    unsafe {
        device.unmap_memory(staging_memory);
        device.destroy_buffer(staging_buffer, None);
        device.free_memory(staging_memory, None);
    }
    if let Err(error) = record_result {
        unsafe {
            device.destroy_image(image, None);
            device.free_memory(memory, None);
        }
        return Err(error);
    }
    let view_info = vk::ImageViewCreateInfo::default()
        .image(image)
        .view_type(vk::ImageViewType::TYPE_2D)
        .format(vk::Format::R8G8B8A8_UNORM)
        .subresource_range(vk::ImageSubresourceRange {
            aspect_mask: vk::ImageAspectFlags::COLOR,
            base_mip_level: 0,
            level_count: 1,
            base_array_layer: 0,
            layer_count: 1,
        });
    let view = match unsafe { device.create_image_view(&view_info, None) } {
        Ok(view) => view,
        Err(error) => {
            unsafe {
                device.destroy_image(image, None);
                device.free_memory(memory, None);
            }
            return Err(result_err("create_image_view(texture)", error));
        }
    };
    Ok((image, memory, view))
}

fn update_descriptors(&self) -> Result<(), String> {
    if self.ground_view == vk::ImageView::null()
        || self.atlas_view == vk::ImageView::null()
        || self.screen_buffer == vk::Buffer::null()
    {
        return Ok(());
    }
    let device = self.device();
    let ground_image = [vk::DescriptorImageInfo::default()
        .image_view(self.ground_view)
        .image_layout(vk::ImageLayout::SHADER_READ_ONLY_OPTIMAL)];
    let ground_sampler = [vk::DescriptorImageInfo::default().sampler(self.sampler_ground)];
    let atlas_image = [vk::DescriptorImageInfo::default()
        .image_view(self.atlas_view)
        .image_layout(vk::ImageLayout::SHADER_READ_ONLY_OPTIMAL)];
    let atlas_sampler = [vk::DescriptorImageInfo::default().sampler(self.sampler_atlas)];
    let buffer_info = [vk::DescriptorBufferInfo::default()
        .buffer(self.screen_buffer)
        .offset(0)
        .range(SCREEN_BYTES as u64)];
    let writes = [
        vk::WriteDescriptorSet::default()
            .dst_set(self.set_ground)
            .dst_binding(0)
            .descriptor_type(vk::DescriptorType::SAMPLED_IMAGE)
            .image_info(&ground_image),
        vk::WriteDescriptorSet::default()
            .dst_set(self.set_ground)
            .dst_binding(1)
            .descriptor_type(vk::DescriptorType::SAMPLER)
            .image_info(&ground_sampler),
        vk::WriteDescriptorSet::default()
            .dst_set(self.set_ground)
            .dst_binding(2)
            .descriptor_type(vk::DescriptorType::UNIFORM_BUFFER)
            .buffer_info(&buffer_info),
        vk::WriteDescriptorSet::default()
            .dst_set(self.set_atlas)
            .dst_binding(0)
            .descriptor_type(vk::DescriptorType::SAMPLED_IMAGE)
            .image_info(&atlas_image),
        vk::WriteDescriptorSet::default()
            .dst_set(self.set_atlas)
            .dst_binding(1)
            .descriptor_type(vk::DescriptorType::SAMPLER)
            .image_info(&atlas_sampler),
        vk::WriteDescriptorSet::default()
            .dst_set(self.set_atlas)
            .dst_binding(2)
            .descriptor_type(vk::DescriptorType::UNIFORM_BUFFER)
            .buffer_info(&buffer_info),
    ];
    unsafe { device.update_descriptor_sets(&writes, &[]) };
    Ok(())
}

fn ensure_instance_capacity(&mut self, required: usize) -> Result<(), String> {
    if required <= self.instance_capacity {
        return Ok(());
    }
    {
        let device = self.device.as_ref().expect("device initialized");
        unsafe {
            device
                .device_wait_idle()
                .map_err(|error| result_err("device_wait_idle", error))?;
        }
    }
    self.destroy_instance_buffer();
    let capacity = required.next_power_of_two().max(INITIAL_INSTANCE_CAPACITY);
    let size = capacity as u64 * INSTANCE_BYTES as u64;
    let (buffer, memory, mapped) =
        self.create_host_buffer(size, vk::BufferUsageFlags::VERTEX_BUFFER)?;
    self.instance_buffer = buffer;
    self.instance_memory = memory;
    self.instance_mapped = mapped;
    self.instance_capacity = capacity;
    Ok(())
}

pub fn resize(&mut self, width: u32, height: u32) -> Result<(), String> {
    let width = width.clamp(16, 8192);
    let height = height.clamp(16, 8192);
    if width == self.width && height == self.height {
        return Ok(());
    }
    {
        let device = self.device.as_ref().expect("device initialized");
        unsafe {
            device
                .device_wait_idle()
                .map_err(|error| result_err("device_wait_idle", error))?;
        }
    }
    self.destroy_size_resources();
    self.width = width;
    self.height = height;
    self.write_screen_uniforms();
    self.init_size_resources()
}

pub fn stats(&self) -> Stats {
    Stats {
        frame_ms: self.frame_ms,
        instances: self.last_instances,
        width: self.width,
        height: self.height,
    }
}

pub fn device_name(&self) -> String {
    let properties = unsafe { self.instance().get_physical_device_properties(self.physical_device) };
    let name = properties.device_name;
    let bytes: Vec<u8> = name.iter().take_while(|&&value| value != 0).map(|&value| value as u8).collect();
    String::from_utf8_lossy(&bytes).into_owned()
}

pub fn render(&mut self, scene: &[u8]) -> Result<Vec<u8>, String> {
    self.render_into(scene)?;
    let len = self.staging_size as usize;
    Ok(unsafe { std::slice::from_raw_parts(self.staging_mapped, len) }.to_vec())
}

pub fn render_into(&mut self, scene: &[u8]) -> Result<(), String> {
    let started = Instant::now();
    let (ground_count, atlas_count) = parse_scene(scene)?;
    let total = ground_count + atlas_count;
    if total == 0 {
        return Err("пустая сцена".to_owned());
    }
    self.ensure_instance_capacity(total)?;
    if self.screen_dirty {
        self.write_screen_uniforms();
    }
    self.write_instances(scene, ground_count, total);

    let device = self.device.as_ref().expect("device initialized");
    unsafe {
        device
            .wait_for_fences(&[self.fence], true, u64::MAX)
            .map_err(|error| result_err("wait_for_fences", error))?;
        device
            .reset_fences(&[self.fence])
            .map_err(|error| result_err("reset_fences", error))?;
        device
            .reset_command_buffer(self.command_buffer, vk::CommandBufferResetFlags::empty())
            .map_err(|error| result_err("reset_command_buffer", error))?;
        let begin = vk::CommandBufferBeginInfo::default()
            .flags(vk::CommandBufferUsageFlags::ONE_TIME_SUBMIT);
        device
            .begin_command_buffer(self.command_buffer, &begin)
            .map_err(|error| result_err("begin_command_buffer", error))?;

        let clear_values = [vk::ClearValue {
            color: vk::ClearColorValue {
                float32: [0.07, 0.11, 0.09, 1.0],
            },
        }];
        let render_area = vk::Rect2D {
            offset: vk::Offset2D { x: 0, y: 0 },
            extent: vk::Extent2D {
                width: self.width,
                height: self.height,
            },
        };
        let render_pass_begin = vk::RenderPassBeginInfo::default()
            .render_pass(self.render_pass)
            .framebuffer(self.framebuffer)
            .render_area(render_area)
            .clear_values(&clear_values);
        device.cmd_begin_render_pass(
            self.command_buffer,
            &render_pass_begin,
            vk::SubpassContents::INLINE,
        );
        device.cmd_bind_pipeline(
            self.command_buffer,
            vk::PipelineBindPoint::GRAPHICS,
            self.pipeline,
        );
        let viewport = vk::Viewport {
            x: 0.0,
            y: 0.0,
            width: self.width as f32,
            height: self.height as f32,
            min_depth: 0.0,
            max_depth: 1.0,
        };
        device.cmd_set_viewport(self.command_buffer, 0, &[viewport]);
        device.cmd_set_scissor(self.command_buffer, 0, &[render_area]);
        device.cmd_bind_vertex_buffers(
            self.command_buffer,
            0,
            &[self.instance_buffer],
            &[0],
        );
        if ground_count > 0 {
            device.cmd_bind_descriptor_sets(
                self.command_buffer,
                vk::PipelineBindPoint::GRAPHICS,
                self.pipeline_layout,
                0,
                &[self.set_ground],
                &[],
            );
            device.cmd_draw(self.command_buffer, 6, ground_count as u32, 0, 0);
        }
        if atlas_count > 0 {
            device.cmd_bind_descriptor_sets(
                self.command_buffer,
                vk::PipelineBindPoint::GRAPHICS,
                self.pipeline_layout,
                0,
                &[self.set_atlas],
                &[],
            );
            device.cmd_draw(
                self.command_buffer,
                6,
                atlas_count as u32,
                0,
                ground_count as u32,
            );
        }
        device.cmd_end_render_pass(self.command_buffer);

        let region = vk::BufferImageCopy::default()
            .buffer_offset(0)
            .buffer_row_length(0)
            .buffer_image_height(0)
            .image_subresource(vk::ImageSubresourceLayers {
                aspect_mask: vk::ImageAspectFlags::COLOR,
                mip_level: 0,
                base_array_layer: 0,
                layer_count: 1,
            })
            .image_offset(vk::Offset3D { x: 0, y: 0, z: 0 })
            .image_extent(vk::Extent3D {
                width: self.width,
                height: self.height,
                depth: 1,
            });
        device.cmd_copy_image_to_buffer(
            self.command_buffer,
            self.color_image,
            vk::ImageLayout::TRANSFER_SRC_OPTIMAL,
            self.staging_buffer,
            &[region],
        );
        let host_barrier = vk::MemoryBarrier::default()
            .src_access_mask(vk::AccessFlags::TRANSFER_WRITE)
            .dst_access_mask(vk::AccessFlags::HOST_READ);
        device.cmd_pipeline_barrier(
            self.command_buffer,
            vk::PipelineStageFlags::TRANSFER,
            vk::PipelineStageFlags::HOST,
            vk::DependencyFlags::empty(),
            &[host_barrier],
            &[],
            &[],
        );
        device
            .end_command_buffer(self.command_buffer)
            .map_err(|error| result_err("end_command_buffer", error))?;
        let submit_buffers = [self.command_buffer];
        let submit = [vk::SubmitInfo::default().command_buffers(&submit_buffers)];
        device
            .queue_submit(self.queue, &submit, self.fence)
            .map_err(|error| result_err("queue_submit", error))?;
        device
            .wait_for_fences(&[self.fence], true, u64::MAX)
            .map_err(|error| result_err("wait_for_fences(frame)", error))?;
        self.frames = self.frames.saturating_add(1);
        self.last_instances = total;
        self.frame_ms = started.elapsed().as_secs_f64() * 1000.0;
        Ok(())
    }
}


fn write_instances(&mut self, scene: &[u8], ground_count: usize, total: usize) {
    let dst = unsafe {
        std::slice::from_raw_parts_mut(self.instance_mapped, total * INSTANCE_BYTES)
    };
    let mut offset = 0;
    for (index, chunk) in scene[8..].chunks_exact(INSTANCE_BYTES).take(total).enumerate() {
        let mut values = [0.0f32; INSTANCE_FLOATS];
        for (slot, raw) in chunk.chunks_exact(4).enumerate() {
            values[slot] = f32::from_le_bytes([raw[0], raw[1], raw[2], raw[3]]);
        }
        if index >= ground_count {
            let (u0, v0, u1, v1) = (values[4], values[5], values[6], values[7]);
            if u0 == 0.0 && v0 == 0.0 && u1 == 0.0 && v1 == 0.0 {
                values[4..8].copy_from_slice(&self.white_uv);
            }
        }
        for (slot, value) in values.iter().enumerate() {
            let target = &mut dst[offset + slot * 4..offset + slot * 4 + 4];
            target.copy_from_slice(&value.to_le_bytes());
        }
        offset += INSTANCE_BYTES;
    }
}

fn destroy_size_resources(&mut self) {
    if let Some(device) = &self.device {
        unsafe {
            if self.framebuffer != vk::Framebuffer::null() {
                device.destroy_framebuffer(self.framebuffer, None);
            }
            if self.color_view != vk::ImageView::null() {
                device.destroy_image_view(self.color_view, None);
            }
            if self.color_image != vk::Image::null() {
                device.destroy_image(self.color_image, None);
            }
            if self.color_memory != vk::DeviceMemory::null() {
                device.free_memory(self.color_memory, None);
            }
            if !self.staging_mapped.is_null() {
                device.unmap_memory(self.staging_memory);
            }
            if self.staging_buffer != vk::Buffer::null() {
                device.destroy_buffer(self.staging_buffer, None);
            }
            if self.staging_memory != vk::DeviceMemory::null() {
                device.free_memory(self.staging_memory, None);
            }
        }
    }
    self.framebuffer = vk::Framebuffer::null();
    self.color_view = vk::ImageView::null();
    self.color_image = vk::Image::null();
    self.color_memory = vk::DeviceMemory::null();
    self.staging_mapped = ptr::null_mut();
    self.staging_buffer = vk::Buffer::null();
    self.staging_memory = vk::DeviceMemory::null();
    self.staging_size = 0;
}

fn destroy_instance_buffer(&mut self) {
    if let Some(device) = &self.device {
        unsafe {
            if !self.instance_mapped.is_null() {
                device.unmap_memory(self.instance_memory);
            }
            if self.instance_buffer != vk::Buffer::null() {
                device.destroy_buffer(self.instance_buffer, None);
            }
            if self.instance_memory != vk::DeviceMemory::null() {
                device.free_memory(self.instance_memory, None);
            }
        }
    }
    self.instance_mapped = ptr::null_mut();
    self.instance_buffer = vk::Buffer::null();
    self.instance_memory = vk::DeviceMemory::null();
    self.instance_capacity = 0;
}

pub fn dispose(mut self) {
    self.release_all();
}

fn release_all(&mut self) {
    if let Some(device) = &self.device {
        unsafe {
            let _ = device.device_wait_idle();
        }
    }
    self.destroy_size_resources();
    self.destroy_instance_buffer();
    if let Some(device) = &self.device {
        unsafe {
            if self.atlas_view != vk::ImageView::null() {
                device.destroy_image_view(self.atlas_view, None);
            }
            if self.atlas_image != vk::Image::null() {
                device.destroy_image(self.atlas_image, None);
            }
            if self.atlas_memory != vk::DeviceMemory::null() {
                device.free_memory(self.atlas_memory, None);
            }
            if self.ground_view != vk::ImageView::null() {
                device.destroy_image_view(self.ground_view, None);
            }
            if self.ground_image != vk::Image::null() {
                device.destroy_image(self.ground_image, None);
            }
            if self.ground_memory != vk::DeviceMemory::null() {
                device.free_memory(self.ground_memory, None);
            }
            if !self.screen_mapped.is_null() {
                device.unmap_memory(self.screen_memory);
            }
            if self.screen_buffer != vk::Buffer::null() {
                device.destroy_buffer(self.screen_buffer, None);
            }
            if self.screen_memory != vk::DeviceMemory::null() {
                device.free_memory(self.screen_memory, None);
            }
            if self.pipeline != vk::Pipeline::null() {
                device.destroy_pipeline(self.pipeline, None);
            }
            if self.pipeline_layout != vk::PipelineLayout::null() {
                device.destroy_pipeline_layout(self.pipeline_layout, None);
            }
            if self.descriptor_pool != vk::DescriptorPool::null() {
                device.destroy_descriptor_pool(self.descriptor_pool, None);
            }
            if self.descriptor_layout != vk::DescriptorSetLayout::null() {
                device.destroy_descriptor_set_layout(self.descriptor_layout, None);
            }
            if self.sampler_ground != vk::Sampler::null() {
                device.destroy_sampler(self.sampler_ground, None);
            }
            if self.sampler_atlas != vk::Sampler::null() {
                device.destroy_sampler(self.sampler_atlas, None);
            }
            if self.render_pass != vk::RenderPass::null() {
                device.destroy_render_pass(self.render_pass, None);
            }
            if self.fence != vk::Fence::null() {
                device.destroy_fence(self.fence, None);
            }
            if self.command_pool != vk::CommandPool::null() {
                device.destroy_command_pool(self.command_pool, None);
            }
        }
    }
    if let Some(device) = self.device.take() {
        unsafe { device.destroy_device(None) };
    }
    if let Some(instance) = self.instance.take() {
        unsafe { instance.destroy_instance(None) };
    }
    self.entry = None;
    self.atlas_regions.clear();
    self.atlas_view = vk::ImageView::null();
    self.atlas_image = vk::Image::null();
    self.atlas_memory = vk::DeviceMemory::null();
    self.ground_view = vk::ImageView::null();
    self.ground_image = vk::Image::null();
    self.ground_memory = vk::DeviceMemory::null();
    self.screen_mapped = ptr::null_mut();
    self.screen_buffer = vk::Buffer::null();
    self.screen_memory = vk::DeviceMemory::null();
    self.pipeline = vk::Pipeline::null();
    self.pipeline_layout = vk::PipelineLayout::null();
    self.descriptor_pool = vk::DescriptorPool::null();
    self.descriptor_layout = vk::DescriptorSetLayout::null();
    self.sampler_ground = vk::Sampler::null();
    self.sampler_atlas = vk::Sampler::null();
    self.render_pass = vk::RenderPass::null();
    self.fence = vk::Fence::null();
    self.command_pool = vk::CommandPool::null();
    self.command_buffer = vk::CommandBuffer::null();
    }
}

impl Drop for Renderer {
    fn drop(&mut self) {
        self.release_all();
    }
}

fn parse_scene(scene: &[u8]) -> Result<(usize, usize), String> {
    if scene.len() < 8 {
        return Err("буфер сцены слишком мал".to_owned());
    }
    let ground = u32::from_le_bytes([scene[0], scene[1], scene[2], scene[3]]) as usize;
    let atlas = u32::from_le_bytes([scene[4], scene[5], scene[6], scene[7]]) as usize;
    let total = ground.saturating_add(atlas);
    if total > 1_000_000 {
        return Err("слишком много инстансов в сцене".to_owned());
    }
    if scene.len() < 8 + total.saturating_mul(INSTANCE_BYTES) {
        return Err("буфер сцены неполный".to_owned());
    }
    Ok((ground, atlas))
}

fn pack_sprites(
    items: &[(String, RgbaImage)],
    width: u32,
    max_height: u32,
) -> Option<(Vec<(usize, u32, u32)>, u32)> {
    let mut x = ATLAS_PADDING;
    let mut y = ATLAS_PADDING;
    let mut row_height = 0;
    let mut placements = Vec::with_capacity(items.len());
    for (index, (_, image)) in items.iter().enumerate() {
        let (w, h) = image.dimensions();
        if w + 2 * ATLAS_PADDING > width || h + 2 * ATLAS_PADDING > max_height {
            return None;
        }
        if x + w + ATLAS_PADDING > width {
            x = ATLAS_PADDING;
            y += row_height + ATLAS_PADDING;
            row_height = 0;
        }
        if y + h + ATLAS_PADDING > max_height {
            return None;
        }
        placements.push((index, x, y));
        x += w + ATLAS_PADDING;
        row_height = row_height.max(h);
    }
    Some((placements, y + row_height + ATLAS_PADDING))
}

// Процедурный белый диск с антиалиасингом: используется для точек снега и
// подложек дропов, чтобы не тащить отдельный PNG.
fn build_disk_sprite(size: u32) -> RgbaImage {
    let mut image = RgbaImage::from_pixel(size, size, image::Rgba([0, 0, 0, 0]));
    let radius = size as f32 / 2.0 - 1.0;
    let center = size as f32 / 2.0;
    for y in 0..size {
        for x in 0..size {
            let dx = x as f32 + 0.5 - center;
            let dy = y as f32 + 0.5 - center;
            let distance = (dx * dx + dy * dy).sqrt();
            let coverage = (radius + 0.5 - distance).clamp(0.0, 1.0);
            if coverage > 0.0 {
                let alpha = (coverage * 255.0).round() as u8;
                image.put_pixel(x, y, image::Rgba([255, 255, 255, alpha]));
            }
        }
    }
    image
}

pub fn build_atlas(
    sprites: &[(String, String)],
    max_dimension: u32,
) -> Result<(RgbaImage, HashMap<String, [f32; 4]>, [f32; 4]), String> {
    let mut loaded: Vec<(String, RgbaImage)> = Vec::new();
    loaded.push(("__disk".to_owned(), build_disk_sprite(64)));
    // Декодирование PNG — основная часть сборки атласа, поэтому параллельно.
    loaded.par_extend(sprites.par_iter().filter_map(|(name, path)| {
        let image = image::open(path).ok()?.to_rgba8();
        (image.width() > 0 && image.height() > 0).then(|| (name.clone(), image))
    }));
    loaded.sort_by(|a, b| b.1.height().cmp(&a.1.height()).then_with(|| a.0.cmp(&b.0)));
    let max_dim = max_dimension.clamp(256, MAX_INSTANCE_DIMENSION);
    let mut chosen = None;
    for width in [512u32, 1024, 2048, 4096] {
        if width > max_dim {
            continue;
        }
        if let Some((placements, used_height)) = pack_sprites(&loaded, width, max_dim) {
            chosen = Some((width, placements, used_height));
            break;
        }
    }
    let Some((width, placements, used_height)) = chosen else {
        return Err("атлас спрайтов не помещается в лимит изображения".to_owned());
    };
    let height = used_height.max(2);
    let mut atlas = RgbaImage::from_pixel(width, height, image::Rgba([0, 0, 0, 0]));
    for y in 0..2 {
        for x in 0..2 {
            atlas.put_pixel(x, y, image::Rgba([255, 255, 255, 255]));
        }
    }
    let mut regions = HashMap::new();
    for (index, x, y) in placements {
        let (name, image) = &loaded[index];
        let (w, h) = image.dimensions();
        image::imageops::replace(&mut atlas, image, i64::from(x), i64::from(y));
        regions.insert(
            name.clone(),
            [
                x as f32 / width as f32,
                y as f32 / height as f32,
                (x + w) as f32 / width as f32,
                (y + h) as f32 / height as f32,
            ],
        );
    }
    let white_uv = [
        0.5 / width as f32,
        0.5 / height as f32,
        0.5 / width as f32,
        0.5 / height as f32,
    ];
    Ok((atlas, regions, white_uv))
}

// ---- Глобальный экземпляр для Ruby ----

static RENDERER: OnceLock<Mutex<Option<Renderer>>> = OnceLock::new();

fn global() -> &'static Mutex<Option<Renderer>> {
    RENDERER.get_or_init(|| Mutex::new(None))
}

pub fn available() -> bool {
    Renderer::available()
}

pub fn init(
    width: u32,
    height: u32,
    ground_path: &str,
    mut sprites: Vec<String>,
) -> Result<bool, String> {
    let mut renderer = global().lock().map_err(|_| "renderer mutex poisoned".to_owned())?;
    if renderer.is_some() {
        let existing = renderer.as_ref().expect("checked");
        if existing.width == width.clamp(16, 8192)
            && existing.height == height.clamp(16, 8192)
            && existing.ground_image != vk::Image::null()
        {
            return Ok(true);
        }
        renderer.take();
    }
    if sprites.len() % 2 != 0 {
        return Err("sprites должен быть списком пар [имя, путь]".to_owned());
    }
    let mut pairs = Vec::new();
    let mut iter = sprites.drain(..);
    while let (Some(name), Some(path)) = (iter.next(), iter.next()) {
        pairs.push((name, path));
    }
    let created = Renderer::create(width, height, ground_path, &pairs)?;
    *renderer = Some(created);
    Ok(true)
}

pub fn resize(width: u32, height: u32) -> Result<bool, String> {
    let mut guard = global().lock().map_err(|_| "renderer mutex poisoned".to_owned())?;
    let Some(renderer) = guard.as_mut() else {
        return Ok(false);
    };
    renderer.resize(width, height)?;
    Ok(true)
}

// Параметры ночного освещения для шейдера: цвет ночи (0..1), сила затемнения
// и плоский список кругов света [x, y, радиус, ...] в пикселях экрана.
pub fn set_night_colors(
    night: [f32; 3],
    darkness: f32,
    lights: &[f32],
) -> Result<bool, String> {
    let mut guard = global().lock().map_err(|_| "renderer mutex poisoned".to_owned())?;
    let Some(renderer) = guard.as_mut() else {
        return Ok(false);
    };
    let circles: Vec<[f32; 4]> = lights
        .chunks_exact(3)
        .take(MAX_LIGHTS)
        .map(|chunk| [chunk[0], chunk[1], chunk[2], 0.0])
        .collect();
    renderer.set_night(night, darkness, &circles);
    Ok(true)
}

// Параметры эффекта перегрева/замерзания для шейдера: цвет рамки (0..1),
// сила 0..1 и признак замерзания (шипы рамки ещё и сверху).
pub fn set_vignette_colors(color: [f32; 3], alpha: f32, frost: bool) -> Result<bool, String> {
    let mut guard = global().lock().map_err(|_| "renderer mutex poisoned".to_owned())?;
    let Some(renderer) = guard.as_mut() else {
        return Ok(false);
    };
    renderer.set_vignette(color, alpha, frost);
    Ok(true)
}

pub fn set_ui_scale(scale: f32) -> Result<bool, String> {
    let mut guard = global().lock().map_err(|_| "renderer mutex poisoned".to_owned())?;
    let Some(renderer) = guard.as_mut() else {
        return Ok(false);
    };
    renderer.set_ui_scale(scale);
    Ok(true)
}

// Колбэк получает срез последнего отрендеренного кадра в памяти staging-буфера,
// что позволяет скопировать пиксели в Ruby-строку без промежуточной Vec-копии.
pub fn frame_visit<R>(scene: &[u8], visit: impl FnOnce(&[u8]) -> R) -> Result<Option<R>, String> {
    let mut guard = global().lock().map_err(|_| "renderer mutex poisoned".to_owned())?;
    let Some(renderer) = guard.as_mut() else {
        return Ok(None);
    };
    renderer.render_into(scene)?;
    let len = renderer.staging_size as usize;
    let slice = unsafe { std::slice::from_raw_parts(renderer.staging_mapped, len) };
    Ok(Some(visit(slice)))
}

// Рендерит кадр и возвращает указатель на staging-буфер (валиден до следующего
// вызова рендера): Ruby рисует его Cairo-сурфейсом без копирования пикселей.
pub fn frame_ptr(scene: &[u8]) -> Result<Option<(usize, u32, u32)>, String> {
    let mut guard = global().lock().map_err(|_| "renderer mutex poisoned".to_owned())?;
    let Some(renderer) = guard.as_mut() else {
        return Ok(None);
    };
    renderer.render_into(scene)?;
    Ok(Some((renderer.staging_mapped as usize, renderer.width, renderer.height)))
}

pub fn frame(scene: &[u8]) -> Result<Option<Vec<u8>>, String> {
    let mut guard = global().lock().map_err(|_| "renderer mutex poisoned".to_owned())?;
    let Some(renderer) = guard.as_mut() else {
        return Ok(None);
    };
    renderer.render(scene).map(Some)
}

pub fn dispose() -> Result<bool, String> {
    let mut guard = global().lock().map_err(|_| "renderer mutex poisoned".to_owned())?;
    let Some(renderer) = guard.take() else {
        return Ok(false);
    };
    renderer.dispose();
    Ok(true)
}

pub fn atlas_uvs_json() -> Result<String, String> {
    let guard = global().lock().map_err(|_| "renderer mutex poisoned".to_owned())?;
    let Some(renderer) = guard.as_ref() else {
        return Ok("{}".to_owned());
    };
    Ok(serde_json::to_string(&renderer.atlas_regions).map_err(|error| error.to_string())?)
}

pub fn stats_json() -> Result<String, String> {
    let guard = global().lock().map_err(|_| "renderer mutex poisoned".to_owned())?;
    let Some(renderer) = guard.as_ref() else {
        return Ok(serde_json::json!({"available": false}).to_string());
    };
    let stats = renderer.stats();
    Ok(serde_json::json!({
        "available": true,
        "frame_ms": stats.frame_ms,
        "instances": stats.instances,
        "width": stats.width,
        "height": stats.height,
        "atlas_sprites": renderer.atlas_regions.len(),
        "frames": renderer.frames,
        "device": renderer.device_name(),
        "cpu_threads": std::thread::available_parallelism().map(|n| n.get()).unwrap_or(1),
        "os": std::env::consts::OS,
        "arch": std::env::consts::ARCH,
    })
    .to_string())
}


#[cfg(test)]
mod tests {
    use super::*;

    fn repo_root() -> std::path::PathBuf {
        std::path::Path::new(env!("CARGO_MANIFEST_DIR")).parent().unwrap().to_path_buf()
    }

    fn player_sprites() -> Vec<(String, String)> {
        let path = repo_root().join("assets/sprites/player.png");
        vec![("player".to_owned(), path.to_string_lossy().into_owned())]
    }

    fn ground_path() -> String {
        repo_root().join("assets/textures/aerial-grass-rock.png").to_string_lossy().into_owned()
    }

    fn scene(ground: &[[f32; 16]], atlas: &[[f32; 16]]) -> Vec<u8> {
        let mut data = Vec::new();
        data.extend_from_slice(&(ground.len() as u32).to_le_bytes());
        data.extend_from_slice(&(atlas.len() as u32).to_le_bytes());
        for instance in ground.iter().chain(atlas.iter()) {
            for value in instance {
                data.extend_from_slice(&value.to_le_bytes());
            }
        }
        data
    }

    fn quad(x: f32, y: f32, w: f32, h: f32, uv: [f32; 4], color: [f32; 4], rotation: f32) -> [f32; 16] {
        let mut instance = [0.0f32; 16];
        instance[0..4].copy_from_slice(&[x, y, w, h]);
        instance[4..8].copy_from_slice(&uv);
        instance[8..12].copy_from_slice(&color);
        instance[12] = rotation;
        instance
    }

    // Инстанс тени-силуэта: та же текстура спрайта, плоский цвет тени и сдвиг верха.
    fn silhouette(x: f32, y: f32, w: f32, h: f32, uv: [f32; 4], color: [f32; 4], shear: [f32; 2]) -> [f32; 16] {
        let mut instance = quad(x, y, w, h, uv, color, 0.0);
        instance[13] = shear[0];
        instance[14] = shear[1];
        instance[15] = 1.0;
        instance
    }

    // Буфер возвращается в BGRA (формат Cairo ARGB32 на little-endian).
    fn pixel(frame: &[u8], width: usize, x: usize, y: usize) -> [u8; 4] {
        let offset = (y * width + x) * 4;
        [frame[offset + 2], frame[offset + 1], frame[offset], frame[offset + 3]]
    }

    #[test]
    fn atlas_packs_sprites_and_white_texel() {
        let (atlas, regions, white) = build_atlas(&player_sprites(), 4096).unwrap();
        assert!(regions.contains_key("player"));
        assert!(regions.contains_key("__disk"));
        assert_eq!(atlas.get_pixel(0, 0)[3], 255);
        assert_eq!(atlas.get_pixel(0, 0)[0], 255);
        assert!(atlas.pixels().filter(|p| p[3] > 0).count() > 1000);
        let uv = regions["player"];
        assert!(uv[0] > 0.0 && uv[2] > uv[0] && uv[3] > uv[1]);
        assert!(white[0] > 0.0 && white[0] == white[2]);
    }

    #[test]
    fn night_overlay_darkens_scene_and_keeps_campfire_radius_bright() {
        if !Renderer::available() {
            return;
        }
        let sprites = player_sprites();
        let mut renderer = Renderer::create(100, 80, &ground_path(), &sprites).unwrap();
        let ground = [quad(0.0, 0.0, 100.0, 80.0, [0.0, 0.0, 1.0, 1.0], [1.0; 4], 0.0)];
        let day = renderer.render(&scene(&ground, &[])).unwrap();
        let day_pixel = pixel(&day, 100, 5, 5);
        let day_far = pixel(&day, 100, 90, 10);

        // Без света вся сцена затемняется цветом ночи.
        renderer.set_night([0.012, 0.024, 0.055], 0.96, &[]);
        let dark = renderer.render(&scene(&ground, &[])).unwrap();
        let dark_pixel = pixel(&dark, 100, 5, 5);
        assert!(
            dark_pixel[0] < day_pixel[0] / 3,
            "ночью земля должна заметно темнеть: {day_pixel:?} -> {dark_pixel:?}"
        );

        // Костёр в (20, 40) с радиусом 24: в центре светло как днём,
        // на краю — плавный переход, вдали — темень.
        renderer.set_night([0.012, 0.024, 0.055], 0.96, &[[20.0, 40.0, 24.0, 0.0]]);
        let lit = renderer.render(&scene(&ground, &[])).unwrap();
        let center = pixel(&lit, 100, 20, 40);
        let halo = pixel(&lit, 100, 32, 40);
        let far = pixel(&lit, 100, 90, 10);
        assert!(center[0] as i32 >= day_pixel[0] as i32 - 4, "в центре света должно быть светло");
        assert!(halo[0] > far[0], "свет должен затухать постепенно");
        assert!(halo[0] < center[0], "на краю радиуса ещё сумерки");
        assert!(far[0] < day_far[0] / 3, "вдали от костра — полная ночь");

        // Сброс освещения возвращает дневную картинку.
        renderer.set_night([0.0, 0.0, 0.0], 0.0, &[]);
        let again = renderer.render(&scene(&ground, &[])).unwrap();
        assert_eq!(pixel(&again, 100, 5, 5), day_pixel);
        renderer.dispose();
    }

    #[test]
    fn night_uniform_is_only_rewritten_when_lighting_changes() {
        if !Renderer::available() {
            return;
        }
        let sprites = player_sprites();
        let mut renderer = Renderer::create(100, 80, &ground_path(), &sprites).unwrap();
        let ground = [quad(0.0, 0.0, 100.0, 80.0, [0.0, 0.0, 1.0, 1.0], [1.0; 4], 0.0)];
        renderer.set_night([0.012, 0.024, 0.055], 0.96, &[[20.0, 40.0, 24.0, 0.0]]);
        assert!(renderer.screen_dirty, "новый свет помечает uniform грязным");
        let first = renderer.render(&scene(&ground, &[])).unwrap();
        assert!(!renderer.screen_dirty, "uniform пишется один раз на кадр");
        renderer.set_night([0.012, 0.024, 0.055], 0.96, &[[20.0, 40.0, 24.0, 0.0]]);
        assert!(!renderer.screen_dirty, "те же параметры ночи не требуют перезаписи");
        let second = renderer.render(&scene(&ground, &[])).unwrap();
        assert_eq!(first, second, "стабильный свет даёт тот же кадр без мерцания");
        renderer.set_night([0.012, 0.024, 0.055], 0.96, &[[26.0, 40.0, 24.0, 0.0]]);
        assert!(renderer.screen_dirty, "смена света снова пишет uniform");
        let moved = renderer.render(&scene(&ground, &[])).unwrap();
        assert_ne!(pixel(&first, 100, 36, 40), pixel(&moved, 100, 36, 40));
        renderer.dispose();
    }

    #[test]
    fn vignette_effect_is_computed_on_gpu_and_reused_when_unchanged() {
        if !Renderer::available() {
            return;
        }
        let sprites = player_sprites();
        let mut renderer = Renderer::create(200, 160, &ground_path(), &sprites).unwrap();
        // Белый экран через белый тексель атласа — предсказуемые цвета пикселей.
        let white = [quad(0.0, 0.0, 200.0, 160.0, [0.0; 4], [1.0; 4], 0.0)];
        let scene_bytes = scene(&[], &white);
        let day = renderer.render(&scene_bytes).unwrap();
        assert_eq!(pixel(&day, 200, 100, 80), [255, 255, 255, 255]);

        // Перегрев: тёплая рамка у краёв, центр не меняется.
        renderer.set_vignette([246.0 / 255.0, 93.0 / 255.0, 29.0 / 255.0], 0.75, false);
        assert!(renderer.screen_dirty, "новый эффект помечает uniform грязным");
        let hot = renderer.render(&scene_bytes).unwrap();
        assert!(!renderer.screen_dirty, "uniform пишется один раз на кадр");
        let edge = pixel(&hot, 200, 2, 80);
        assert!(edge[0] >= 250, "край окрашен в тёплый цвет: {edge:?}");
        assert!(edge[1] < 230 && edge[2] < 210, "край тёплый, не белый: {edge:?}");
        assert_eq!(pixel(&hot, 200, 100, 80), [255, 255, 255, 255], "центр экрана не затронут");
        let bottom = pixel(&hot, 200, 16, 158);
        assert!(bottom[1] < 200, "у нижнего края есть зубчатые шипы: {bottom:?}");

        // Замерзание: тот же эффект холодного цвета и шипы ещё и сверху.
        let cold_color = [171.0 / 255.0, 222.0 / 255.0, 247.0 / 255.0];
        renderer.set_vignette(cold_color, 0.75, false);
        let cold = renderer.render(&scene_bytes).unwrap();
        renderer.set_vignette(cold_color, 0.75, true);
        assert!(renderer.screen_dirty, "признак замерзания меняет uniform");
        let frost = renderer.render(&scene_bytes).unwrap();
        let top_cold = pixel(&cold, 200, 16, 4);
        let top_frost = pixel(&frost, 200, 16, 4);
        assert_ne!(top_cold, top_frost, "при замерзании сверху появляются шипы");
        let cold_edge = pixel(&cold, 200, 2, 80);
        assert!(cold_edge[2] > cold_edge[0], "холодная рамка голубая: {cold_edge:?}");

        // Те же параметры эффекта не требуют перезаписи uniform.
        renderer.set_vignette(cold_color, 0.75, true);
        assert!(!renderer.screen_dirty, "повторный эффект не гоняет uniform");

        // Отключение эффекта возвращает исходную картинку.
        renderer.set_vignette([0.0; 3], 0.0, false);
        assert!(renderer.screen_dirty);
        let again = renderer.render(&scene_bytes).unwrap();
        assert_eq!(pixel(&again, 200, 2, 80), [255, 255, 255, 255]);
        assert_eq!(pixel(&again, 200, 100, 80), [255, 255, 255, 255]);

        // При масштабе интерфейса 2 рамка вдвое толще: точка, бывшая вне рамки,
        // оказывается внутри неё.
        renderer.set_vignette(cold_color, 0.75, false);
        let unscaled = renderer.render(&scene_bytes).unwrap();
        assert_eq!(pixel(&unscaled, 200, 80, 80), [255, 255, 255, 255]);
        renderer.set_ui_scale(2.0);
        assert!(renderer.screen_dirty, "новый масштаб помечает uniform грязным");
        let scaled = renderer.render(&scene_bytes).unwrap();
        assert_ne!(pixel(&scaled, 200, 80, 80), [255, 255, 255, 255]);
        renderer.dispose();
    }

    #[test]
    fn renders_textured_quads_sprites_and_resizes() {
        if !Renderer::available() {
            return;
        }
        let sprites = player_sprites();
        let mut renderer = Renderer::create(100, 80, &ground_path(), &sprites).unwrap();
        // Пустая сцена — ошибка, но рендерер остаётся работоспособным.
        assert!(renderer.render(&[]).is_err());
        let ground = [quad(0.0, 0.0, 100.0, 80.0, [0.0, 0.0, 1.0, 1.0], [1.0; 4], 0.0)];
        let output = renderer.render(&scene(&ground, &[])).unwrap();
        assert_eq!(output.len(), 100 * 80 * 4);
        let ground_pixel = pixel(&output, 100, 5, 5);
        assert!(ground_pixel[0] > 20 || ground_pixel[1] > 20);

        // Цветной квад через белый тексель атласа.
        let red = [quad(10.0, 10.0, 20.0, 20.0, [0.0; 4], [1.0, 0.0, 0.0, 1.0], 0.0)];
        let output = renderer.render(&scene(&ground, &red)).unwrap();
        assert_eq!(pixel(&output, 100, 15, 15), [255, 0, 0, 255]);
        assert_eq!(pixel(&output, 100, 5, 5), ground_pixel);

        // Спрайт с UV из атласа рисует непрозрачные пиксели кожи игрока.
        let uv = renderer.atlas_regions["player"];
        let sprite = [quad(10.0, 10.0, 40.0, 40.0, uv, [1.0; 4], 0.0)];
        let output = renderer.render(&scene(&ground, &sprite)).unwrap();
        assert_eq!(pixel(&output, 100, 30, 30), [215, 169, 132, 255]);

        // Поворот на 180 градусов сохраняет центр квада на месте.
        let rotated = [quad(10.0, 10.0, 20.0, 20.0, [0.0; 4], [0.0, 1.0, 0.0, 1.0], std::f32::consts::PI)];
        let output = renderer.render(&scene(&ground, &rotated)).unwrap();
        assert_eq!(pixel(&output, 100, 20, 20), [0, 255, 0, 255]);

        // Перекрытие полупрозрачным белым квадом.
        let overlay = [quad(0.0, 0.0, 100.0, 80.0, [0.0; 4], [1.0, 1.0, 1.0, 0.5], 0.0)];
        let output = renderer.render(&scene(&ground, &overlay)).unwrap();
        let blended = pixel(&output, 100, 5, 5);
        assert!(blended[0] > ground_pixel[0] && blended[0] < 255);

        renderer.resize(64, 48).unwrap();
        assert_eq!(renderer.stats().width, 64);
        assert_eq!(renderer.stats().height, 48);
        let ground64 = [quad(0.0, 0.0, 64.0, 48.0, [0.0, 0.0, 1.0, 1.0], [1.0; 4], 0.0)];
        let output = renderer.render(&scene(&ground64, &[])).unwrap();
        assert_eq!(output.len(), 64 * 48 * 4);
        renderer.resize(64, 48).unwrap();
        renderer.dispose();
    }

    #[test]
    fn silhouette_instances_repeat_sprite_shape_with_flat_color_and_shear() {
        if !Renderer::available() {
            return;
        }
        let sprites = player_sprites();
        let mut renderer = Renderer::create(120, 120, &ground_path(), &sprites).unwrap();
        let ground = [quad(0.0, 0.0, 120.0, 120.0, [0.0, 0.0, 1.0, 1.0], [1.0; 4], 0.0)];
        let bare = renderer.render(&scene(&ground, &[])).unwrap();
        let uv = renderer.atlas_regions["player"];
        let shadow_color = [8.0 / 255.0, 12.0 / 255.0, 22.0 / 255.0, 0.6];

        // Тень — силуэт спрайта: форма из альфы текстуры, цвет — плоский цвет тени.
        let plain = silhouette(40.0, 60.0, 40.0, 40.0, uv, shadow_color, [0.0, 0.0]);
        let frame = renderer.render(&scene(&ground, &[plain])).unwrap();
        let center = pixel(&frame, 120, 60, 80);
        let center_bare = pixel(&bare, 120, 60, 80);
        assert_ne!(center, center_bare, "в непрозрачной части спрайта есть тень");
        assert!(
            center[0] < center_bare[0] && center[1] < center_bare[1],
            "тень затемняет землю: {center:?} vs {center_bare:?}"
        );
        let changed = (60..100)
            .flat_map(|y| (40..80).map(move |x| (x, y)))
            .filter(|(x, y)| pixel(&frame, 120, *x, *y) != pixel(&bare, 120, *x, *y))
            .count();
        assert!(changed > 100, "часть квада спрайта должна быть закрашена: {changed}");
        assert!(
            changed < 40 * 40 - 50,
            "прозрачные углы спрайта не дают тени — это силуэт, а не прямоугольник: {changed}"
        );

        // Сдвиг верха тени вдоль направления тени: низ остаётся на месте.
        let max_x = |image: &[u8]| {
            (0..120usize)
                .flat_map(|y| (0..120usize).map(move |x| (x, y)))
                .filter(|(x, y)| pixel(image, 120, *x, *y) != pixel(&bare, 120, *x, *y))
                .map(|(x, _)| x)
                .max()
                .unwrap_or(0)
        };
        assert!(max_x(&frame) <= 81, "без сдвига тень не выходит за квад спрайта");
        let sheared = silhouette(40.0, 60.0, 40.0, 40.0, uv, shadow_color, [24.0, 0.0]);
        let sheared_frame = renderer.render(&scene(&ground, &[sheared])).unwrap();
        assert!(
            max_x(&sheared_frame) >= 84,
            "верх тени сдвигается вдоль направления тени: {}",
            max_x(&sheared_frame)
        );
        let bottom = (90..100)
            .flat_map(|y| (40..80).map(move |x| (x, y)))
            .filter(|(x, y)| pixel(&sheared_frame, 120, *x, *y) != pixel(&bare, 120, *x, *y))
            .count();
        assert!(bottom > 20, "основание тени остаётся на месте: {bottom}");
        renderer.dispose();
    }
}
