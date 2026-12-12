require "wgpu"
require "../renderer"
require "../window/glfw_window"
require "./quad_builder"

{% if flag?(:darwin) %}
  lib LibObjC
    fun get_class = objc_getClass(name : LibC::Char*) : Void*
    fun register_name = sel_registerName(name : LibC::Char*) : Void*
    fun msg_send = objc_msgSend(receiver : Void*, sel : Void*, arg : Void*) : Void*
  end
{% elsif flag?(:win32) %}
  lib LibKernel32
    fun get_module_handle_w = GetModuleHandleW(name : UInt16*) : Void*
  end
{% end %}

module Crune
  # Headless and windowed GPU renderer backed by raj/wgpu-cr.
  #
  # The same WGSL batched-quad pipeline targets either:
  # * an offscreen `RGBA8Unorm` texture for PNG readback, or
  # * a live GLFW-backed `WGPUSurface` acquired and presented each frame.
  #
  # Borders, focus rings, and bitmap glyph pixels are expanded into one vertex
  # batch. The offscreen path copies the texture into a 256-byte-row-aligned
  # staging buffer; the windowed path presents the surface texture directly.
  class WgpuRenderer < Renderer
    FORMAT            = LibWGPU::TextureFormat::RGBA8Unorm
    VERTEX_BYTES      = 12 * sizeof(Float32)
    STAGING_ALIGNMENT = 256

    WGSL = <<-WGSL
      struct Uniforms {
        viewport: vec2<f32>,
        padding: vec2<f32>,
      };

      @group(0) @binding(0) var<uniform> uniforms: Uniforms;

      struct VertexInput {
        @location(0) position: vec2<f32>,
        @location(1) color: vec4<f32>,
        @location(2) rect: vec4<f32>,
        @location(3) shape: vec2<f32>,
      };

      struct VertexOutput {
        @builtin(position) position: vec4<f32>,
        @location(0) color: vec4<f32>,
        @location(1) rect: vec4<f32>,
        @location(2) shape: vec2<f32>,
      };

      @vertex
      fn vs_main(input: VertexInput) -> VertexOutput {
        let width = max(uniforms.viewport.x, 1.0);
        let height = max(uniforms.viewport.y, 1.0);
        let ndc = vec2<f32>(
          input.position.x / width * 2.0 - 1.0,
          1.0 - input.position.y / height * 2.0
        );
        var output: VertexOutput;
        output.position = vec4<f32>(ndc, 0.0, 1.0);
        output.color = input.color;
        output.rect = input.rect;
        output.shape = input.shape;
        return output;
      }

      // shape.x = corner radius, shape.y = stroke width (0 = filled). Plain
      // quads skip the distance field so they stay pixel-exact. Matches
      // Crune::Quad#coverage in the software renderer.
      @fragment
      fn fs_main(input: VertexOutput) -> @location(0) vec4<f32> {
        if (input.shape.x <= 0.0 && input.shape.y <= 0.0) {
          return input.color;
        }
        let half_size = input.rect.zw * 0.5;
        let center = input.rect.xy + half_size;
        let radius = clamp(input.shape.x, 0.0, min(half_size.x, half_size.y));
        let q = abs(input.position.xy - center) - (half_size - vec2<f32>(radius, radius));
        let distance = length(max(q, vec2<f32>(0.0, 0.0))) + min(max(q.x, q.y), 0.0) - radius;
        var coverage = clamp(0.5 - distance, 0.0, 1.0);
        if (input.shape.y > 0.0) {
          coverage = coverage * clamp(distance + input.shape.y + 0.5, 0.0, 1.0);
        }
        return vec4<f32>(input.color.rgb, input.color.a * coverage);
      }
      WGSL

    # Textured image pipeline. `shape.x` is a corner radius and `shape.y` an
    # opacity multiplier; the same rounded-box SDF as the quad shader masks the
    # sample.
    IMAGE_WGSL = <<-WGSL
      struct Uniforms {
        viewport: vec2<f32>,
        padding: vec2<f32>,
      };

      @group(0) @binding(0) var<uniform> uniforms: Uniforms;
      @group(0) @binding(1) var image_tex: texture_2d<f32>;
      @group(0) @binding(2) var image_sampler: sampler;

      struct VertexInput {
        @location(0) position: vec2<f32>,
        @location(1) uv: vec2<f32>,
        @location(2) rect: vec4<f32>,
        @location(3) shape: vec2<f32>,
      };

      struct VertexOutput {
        @builtin(position) position: vec4<f32>,
        @location(0) uv: vec2<f32>,
        @location(1) rect: vec4<f32>,
        @location(2) shape: vec2<f32>,
      };

      @vertex
      fn vs_image(input: VertexInput) -> VertexOutput {
        let width = max(uniforms.viewport.x, 1.0);
        let height = max(uniforms.viewport.y, 1.0);
        let ndc = vec2<f32>(
          input.position.x / width * 2.0 - 1.0,
          1.0 - input.position.y / height * 2.0
        );
        var output: VertexOutput;
        output.position = vec4<f32>(ndc, 0.0, 1.0);
        output.uv = input.uv;
        output.rect = input.rect;
        output.shape = input.shape;
        return output;
      }

      @fragment
      fn fs_image(input: VertexOutput) -> @location(0) vec4<f32> {
        var color = textureSample(image_tex, image_sampler, input.uv);
        color.a = color.a * input.shape.y;
        if (input.shape.x > 0.0) {
          let half_size = input.rect.zw * 0.5;
          let center = input.rect.xy + half_size;
          let radius = clamp(input.shape.x, 0.0, min(half_size.x, half_size.y));
          let q = abs(input.position.xy - center) - (half_size - vec2<f32>(radius, radius));
          let distance = length(max(q, vec2<f32>(0.0, 0.0))) + min(max(q.x, q.y), 0.0) - radius;
          color.a = color.a * clamp(0.5 - distance, 0.0, 1.0);
        }
        if (color.a <= 0.0) {
          discard;
        }
        return color;
      }
      WGSL

    # Interleaved position.xy + color.rgba + quad rect.xywh + shape
    # (radius, stroke) vertex. All fields are Float32 so the Crystal struct can
    # be uploaded directly.
    struct GpuVertex
      getter x : Float32
      getter y : Float32
      getter r : Float32
      getter g : Float32
      getter b : Float32
      getter a : Float32
      getter rect_x : Float32
      getter rect_y : Float32
      getter rect_w : Float32
      getter rect_h : Float32
      getter radius : Float32
      getter stroke : Float32

      def initialize(@x, @y, @r, @g, @b, @a, @rect_x, @rect_y, @rect_w, @rect_h, @radius, @stroke)
      end
    end

    IMAGE_VERTEX_BYTES = 10 * sizeof(Float32)

    # Interleaved position.xy + uv.xy + destination rect.xywh + shape
    # (radius, opacity) for texture draws.
    struct ImageVertex
      getter x : Float32
      getter y : Float32
      getter u : Float32
      getter v : Float32
      getter rect_x : Float32
      getter rect_y : Float32
      getter rect_w : Float32
      getter rect_h : Float32
      getter radius : Float32
      getter opacity : Float32

      def initialize(@x, @y, @u, @v, @rect_x, @rect_y, @rect_w, @rect_h, @radius, @opacity)
      end
    end

    private record DrawRange,
      first_vertex : Int32,
      vertex_count : Int32,
      clip : Rect?

    private record ImageCacheKey,
      address : UInt64,
      width : Int32,
      height : Int32,
      linearize : Bool,
      tint : Color?,
      tint_mode : TintMode

    private record ImageCacheEntry,
      pixels : Pixels,
      texture : WGPU::Texture,
      view : WGPU::TextureView

    private record QuadRenderRun,
      buffer : WGPU::Buffer,
      ranges : Array(DrawRange)

    private record ImageRenderRun,
      buffer : WGPU::Buffer,
      bind_group : WGPU::BindGroup,
      clip : Rect?

    IMAGE_CACHE_MAX_ENTRIES = 64
    IMAGE_CACHE_MAX_BYTES   = 64_i64 * 1024 * 1024

    getter background : Color
    getter adapter_description : String?
    getter? initialized : Bool
    getter? surface_attached : Bool
    getter surface_width : Int32
    getter surface_height : Int32
    getter surface_frames_presented : Int32
    property pixel_scale : Float64

    @device : WGPU::Device?
    @adapter : WGPU::Adapter?
    @instance : WGPU::Instance?
    @shader : WGPU::ShaderModule?
    @pipeline : WGPU::RenderPipeline?
    @bind_group_layout : WGPU::BindGroupLayout?
    @image_shader : WGPU::ShaderModule?
    @image_pipeline : WGPU::RenderPipeline?
    @image_bind_group_layout : WGPU::BindGroupLayout?
    @surface : WGPU::Surface?
    @surface_format : LibWGPU::TextureFormat?
    @surface_pipeline : WGPU::RenderPipeline?
    @surface_bind_group_layout : WGPU::BindGroupLayout?
    @surface_image_pipeline : WGPU::RenderPipeline?
    @surface_image_bind_group_layout : WGPU::BindGroupLayout?
    @sampler : WGPU::Sampler?
    @image_cache : Hash(ImageCacheKey, ImageCacheEntry)
    @image_cache_order : Deque(ImageCacheKey)
    @image_cache_bytes : Int64
    @target_texture : WGPU::Texture?
    @target_view : WGPU::TextureView?
    @target_width : Int32 = 0
    @target_height : Int32 = 0

    def initialize(@background : Color = Color.from_hex("#FFFFFF"))
      @initialized = false
      @surface_attached = false
      @adapter_description = nil
      @surface_width = 0
      @surface_height = 0
      @surface_frames_presented = 0
      @pixel_scale = 1.0
      @image_cache = Hash(ImageCacheKey, ImageCacheEntry).new
      @image_cache_order = Deque(ImageCacheKey).new
      @image_cache_bytes = 0_i64
    end

    # Number of cached image textures (diagnostics and tests).
    def image_cache_size : Int32
      @image_cache.size
    end

    # Render a frame to the cached offscreen texture and read it back.
    def render(root : Node, viewport : Size) : Frame
      factor = @pixel_scale > 0.0 ? @pixel_scale : 1.0
      width = (viewport.width * factor).round.to_i
      height = (viewport.height * factor).round.to_i
      if width < 1 || height < 1
        raise ArgumentError.new("viewport must be at least 1x1, got #{width}x#{height}")
      end

      device, pipeline, bind_group_layout, image_pipeline, image_bind_group_layout = ensure_offscreen_gpu
      target_texture, target_view = ensure_target(device, width, height)
      submit_paint_pass(device, target_view, pipeline, bind_group_layout, image_pipeline, image_bind_group_layout, width, height, QuadBuilder.build(root, factor), linearize: false)

      staging = device.create_buffer(
        aligned_bytes_per_row(width) * height,
        LibWGPU::BufferUsage::MapRead | LibWGPU::BufferUsage::CopyDst,
        label: "crune staging",
      )

      begin
        encoder = device.create_command_encoder
        encoder.copy_texture_to_buffer(
          target_texture,
          staging,
          bytes_per_row: aligned_bytes_per_row(width),
          width: width,
          height: height,
        )
        device.queue.submit(encoder.finish)

        pixels = read_staging(staging, width, height)
        Frame.from_rgba(width, height, pixels)
      ensure
        staging.release
      end
    end

    # Attach GLFW's native window handle to a new WebGPU surface.
    #
    # This initializes the adapter with the surface as a compatibility
    # constraint and builds a pipeline using the surface's preferred format.
    def attach_window(window : GlfwWindow) : Nil
      if @surface
        detach_surface
      elsif @pipeline
        # Offscreen initialization may have selected an adapter without a
        # surface compatibility constraint. Reset so the window can pick a
        # presentation-capable adapter from scratch.
        close
      end

      instance = ensure_instance
      surface = create_surface(instance, window)
      begin
        adapter = @adapter ||= instance.request_adapter(compatible_surface: surface)
        @adapter_description = "#{adapter.info.description} (#{adapter.info.backend_type})"
        device = @device ||= adapter.request_device
        capabilities = surface.capabilities(adapter)
        format = capabilities.formats.first? || raise "GPU surface exposes no supported texture formats"

        width, height = window.framebuffer_size
        width = Math.max(1, width)
        height = Math.max(1, height)
        surface.configure(device, format, width, height)
        @pixel_scale = window.content_scale > 0.0 ? window.content_scale : 1.0

        pipeline, bind_group_layout, image_pipeline, image_bind_group_layout = build_pipeline(device, format)
        @surface = surface
        @surface_format = format
        @surface_pipeline = pipeline
        @surface_bind_group_layout = bind_group_layout
        @surface_image_pipeline = image_pipeline
        @surface_image_bind_group_layout = image_bind_group_layout
        @surface_width = width
        @surface_height = height
        @surface_attached = true
      rescue ex
        surface.release
        raise ex
      end
    end

    # Reconfigure the swapchain after a window resize. Dimensions are physical
    # framebuffer pixels; `scale` maps logical Yoga coordinates to those pixels.
    def resize_surface(width : Int32, height : Int32, scale : Float64 = @pixel_scale) : Nil
      surface = @surface
      return unless surface
      return if width < 1 || height < 1

      @pixel_scale = scale if scale > 0.0
      return if width == @surface_width && height == @surface_height

      configure_surface(surface, width, height)
    end

    # Render the shared quad batch into the live swapchain and present it.
    # Returns false when no frame was available (minimized/outdated surface).
    def render_to_surface(root : Node, viewport : Size) : Bool
      surface = @surface || raise "GPU surface is not attached"
      pipeline = @surface_pipeline || raise "GPU surface pipeline is not initialized"
      bind_group_layout = @surface_bind_group_layout.not_nil!
      image_pipeline = @surface_image_pipeline || raise "GPU surface image pipeline is not initialized"
      image_bind_group_layout = @surface_image_bind_group_layout.not_nil!
      device = @device.not_nil!
      factor = @pixel_scale > 0.0 ? @pixel_scale : 1.0
      logical_width = viewport.width
      logical_height = viewport.height
      return false if logical_width < 1.0 || logical_height < 1.0

      width = (logical_width * factor).round.to_i
      height = (logical_height * factor).round.to_i
      return false if width < 1 || height < 1

      resize_surface(width, height, factor) if width != @surface_width || height != @surface_height
      texture = acquire_surface_texture
      return false unless texture

      ops = QuadBuilder.build(root, factor)
      texture.use do |surface_texture|
        view = surface_texture.create_view
        begin
          submit_paint_pass(device, view, pipeline, bind_group_layout, image_pipeline, image_bind_group_layout, width, height, ops, linearize: surface_srgb?)
          surface.present
          @surface_frames_presented += 1
          true
        ensure
          view.release
        end
      end
    end

    # Release the surface and its format-specific pipeline while keeping the
    # device alive for possible offscreen rendering.
    def detach_surface : Nil
      @surface.try &.unconfigure
      @surface_pipeline.try &.release
      @surface_bind_group_layout.try &.release
      @surface_image_pipeline.try &.release
      @surface_image_bind_group_layout.try &.release
      @surface.try &.release

      @surface = nil
      @surface_format = nil
      @surface_pipeline = nil
      @surface_bind_group_layout = nil
      @surface_image_pipeline = nil
      @surface_image_bind_group_layout = nil
      @surface_attached = false
      @surface_width = 0
      @surface_height = 0
    end

    # Explicitly release cached GPU resources. Safe to call more than once.
    def close : Nil
      detach_surface
      clear_image_cache

      @target_view.try &.release
      @target_texture.try &.release
      @pipeline.try &.release
      @bind_group_layout.try &.release
      @image_pipeline.try &.release
      @image_bind_group_layout.try &.release
      @sampler.try &.release
      @shader.try &.release
      @image_shader.try &.release
      @device.try &.release
      @adapter.try &.release
      @instance.try &.release

      @target_view = nil
      @target_texture = nil
      @pipeline = nil
      @bind_group_layout = nil
      @image_pipeline = nil
      @image_bind_group_layout = nil
      @sampler = nil
      @shader = nil
      @image_shader = nil
      @device = nil
      @adapter = nil
      @instance = nil
      @initialized = false
      @target_width = 0
      @target_height = 0
      @surface_frames_presented = 0
    end

    private def ensure_instance : WGPU::Instance
      @instance ||= WGPU::Instance.new
    end

    private def ensure_offscreen_gpu : {WGPU::Device, WGPU::RenderPipeline, WGPU::BindGroupLayout, WGPU::RenderPipeline, WGPU::BindGroupLayout}
      device = ensure_device
      unless pipeline = @pipeline
        pipeline, bind_group_layout, image_pipeline, image_bind_group_layout = build_pipeline(device, FORMAT)
        @pipeline = pipeline
        @bind_group_layout = bind_group_layout
        @image_pipeline = image_pipeline
        @image_bind_group_layout = image_bind_group_layout
      end
      {device, pipeline, @bind_group_layout.not_nil!, @image_pipeline.not_nil!, @image_bind_group_layout.not_nil!}
    end

    private def ensure_device : WGPU::Device
      if device = @device
        return device
      end

      adapter = @adapter ||= begin
        discovered = ensure_instance.request_adapter
        @adapter_description = "#{discovered.info.description} (#{discovered.info.backend_type})"
        discovered
      end
      @device = adapter.request_device
    end

    private def ensure_shader(device : WGPU::Device) : WGPU::ShaderModule
      @shader ||= device.create_shader_module(WGSL, "crune quads")
    end

    private def ensure_image_shader(device : WGPU::Device) : WGPU::ShaderModule
      @image_shader ||= device.create_shader_module(IMAGE_WGSL, "crune images")
    end

    private def blend_state : LibWGPU::BlendState
      blend_component = LibWGPU::BlendComponent.new(
        operation: LibWGPU::BlendOperation::Add,
        src_factor: LibWGPU::BlendFactor::SrcAlpha,
        dst_factor: LibWGPU::BlendFactor::OneMinusSrcAlpha,
      )
      alpha_component = LibWGPU::BlendComponent.new(
        operation: LibWGPU::BlendOperation::Add,
        src_factor: LibWGPU::BlendFactor::One,
        dst_factor: LibWGPU::BlendFactor::OneMinusSrcAlpha,
      )
      LibWGPU::BlendState.new(color: blend_component, alpha: alpha_component)
    end

    private def build_pipeline(
      device : WGPU::Device,
      format : LibWGPU::TextureFormat,
    ) : {WGPU::RenderPipeline, WGPU::BindGroupLayout, WGPU::RenderPipeline, WGPU::BindGroupLayout}
      shader = ensure_shader(device)
      blend = blend_state
      vertex_layout = WGPU::VertexBufferLayout.new(
        array_stride: VERTEX_BYTES.to_u64,
        attributes: [
          WGPU::VertexAttribute.new(
            format: LibWGPU::VertexFormat::Float32x2,
            offset: 0_u64,
            shader_location: 0_u32,
          ),
          WGPU::VertexAttribute.new(
            format: LibWGPU::VertexFormat::Float32x4,
            offset: (2 * sizeof(Float32)).to_u64,
            shader_location: 1_u32,
          ),
          WGPU::VertexAttribute.new(
            format: LibWGPU::VertexFormat::Float32x4,
            offset: (6 * sizeof(Float32)).to_u64,
            shader_location: 2_u32,
          ),
          WGPU::VertexAttribute.new(
            format: LibWGPU::VertexFormat::Float32x2,
            offset: (10 * sizeof(Float32)).to_u64,
            shader_location: 3_u32,
          ),
        ],
      )
      pipeline = device.create_render_pipeline(
        WGPU::VertexState.new(shader, "vs_main", [vertex_layout]),
        WGPU::FragmentState.new(
          shader,
          [WGPU::ColorTargetState.new(format, blend: blend)],
          "fs_main",
        ),
        label: "crune batched quads",
      )
      bind_group_layout = pipeline.bind_group_layout(0)

      image_shader = ensure_image_shader(device)
      image_vertex_layout = WGPU::VertexBufferLayout.new(
        array_stride: IMAGE_VERTEX_BYTES.to_u64,
        attributes: [
          WGPU::VertexAttribute.new(
            format: LibWGPU::VertexFormat::Float32x2,
            offset: 0_u64,
            shader_location: 0_u32,
          ),
          WGPU::VertexAttribute.new(
            format: LibWGPU::VertexFormat::Float32x2,
            offset: (2 * sizeof(Float32)).to_u64,
            shader_location: 1_u32,
          ),
          WGPU::VertexAttribute.new(
            format: LibWGPU::VertexFormat::Float32x4,
            offset: (4 * sizeof(Float32)).to_u64,
            shader_location: 2_u32,
          ),
          WGPU::VertexAttribute.new(
            format: LibWGPU::VertexFormat::Float32x2,
            offset: (8 * sizeof(Float32)).to_u64,
            shader_location: 3_u32,
          ),
        ],
      )
      image_pipeline = device.create_render_pipeline(
        WGPU::VertexState.new(image_shader, "vs_image", [image_vertex_layout]),
        WGPU::FragmentState.new(
          image_shader,
          [WGPU::ColorTargetState.new(format, blend: blend)],
          "fs_image",
        ),
        label: "crune textured images",
      )
      image_bind_group_layout = image_pipeline.bind_group_layout(0)
      @initialized = true
      {pipeline, bind_group_layout, image_pipeline, image_bind_group_layout}
    end

    private def ensure_target(device : WGPU::Device, width : Int32, height : Int32) : {WGPU::Texture, WGPU::TextureView}
      if texture = @target_texture
        view = @target_view.not_nil!
        return {texture, view} if @target_width == width && @target_height == height
      end

      @target_view.try &.release
      @target_texture.try &.release

      texture = device.create_texture(
        width,
        height,
        format: FORMAT,
        usage: LibWGPU::TextureUsage::RenderAttachment | LibWGPU::TextureUsage::CopySrc,
        label: "crune offscreen target",
      )
      view = texture.create_view(label: "crune offscreen target view")
      @target_texture = texture
      @target_view = view
      @target_width = width
      @target_height = height
      {texture, view}
    end

    private def configure_surface(surface : WGPU::Surface, width : Int32, height : Int32) : Nil
      device = @device || raise "GPU device is not initialized"
      format = @surface_format || raise "GPU surface format is not initialized"
      surface.configure(device, format, width, height)
      @surface_width = width
      @surface_height = height
    end

    private def acquire_surface_texture : WGPU::Texture?
      # Resize callbacks reconfigure the surface before the next frame. Do not
      # reconfigure again here; some wgpu-native backends abort on a redundant
      # configure immediately after a resize. A nil result skips this frame.
      @surface.not_nil!.current_texture
    end

    private def submit_paint_pass(
      device : WGPU::Device,
      view : WGPU::TextureView,
      quad_pipeline : WGPU::RenderPipeline,
      quad_layout : WGPU::BindGroupLayout,
      image_pipeline : WGPU::RenderPipeline,
      image_layout : WGPU::BindGroupLayout,
      width : Int32,
      height : Int32,
      ops : Array(PaintOp),
      linearize : Bool,
    ) : Nil
      uniform_buffer = device.create_buffer_with_data(
        Slice[width.to_f32, height.to_f32, 0.0_f32, 0.0_f32],
        LibWGPU::BufferUsage::Uniform,
      )
      sampler = @sampler ||= device.create_sampler(
        mag_filter: LibWGPU::FilterMode::Linear,
        min_filter: LibWGPU::FilterMode::Linear,
        label: "crune image sampler",
      )

      buffers = [] of WGPU::Buffer
      bind_groups = [] of WGPU::BindGroup
      runs = [] of QuadRenderRun | ImageRenderRun

      begin
        quad_bind_group = device.create_bind_group(quad_layout, {0 => uniform_buffer})
        bind_groups << quad_bind_group

        index = 0
        while index < ops.size
          op = ops[index]
          if op.is_a?(Quad)
            quads = [] of Quad
            while index < ops.size
              candidate = ops[index]
              break unless candidate.is_a?(Quad)
              quads << candidate
              index += 1
            end
            vertices, ranges = build_batch(quads, linearize)
            next if vertices.empty?

            buffer = device.create_buffer_with_data(
              Slice(GpuVertex).new(vertices.to_unsafe, vertices.size),
              LibWGPU::BufferUsage::Vertex,
              label: "crune quad vertices",
            )
            buffers << buffer
            runs << QuadRenderRun.new(buffer, ranges)
          else
            image = op.as(ImagePaint)
            index += 1
            next if image.clip.try(&.empty?)

            image_view = cached_image_view(device, image, linearize)
            image_bind_group = device.create_bind_group(
              image_layout,
              {0 => uniform_buffer, 1 => image_view, 2 => sampler},
            )
            bind_groups << image_bind_group
            vertices = image_vertices(image)
            buffer = device.create_buffer_with_data(
              Slice(ImageVertex).new(vertices.to_unsafe, vertices.size),
              LibWGPU::BufferUsage::Vertex,
              label: "crune image vertices",
            )
            buffers << buffer
            runs << ImageRenderRun.new(buffer, image_bind_group, image.clip)
          end
        end

        encoder = device.create_command_encoder
        # One pass per frame. Switching pipelines inside a pass is much cheaper
        # than beginning a new pass at every image boundary.
        attachment = WGPU::ColorAttachment.new(view, clear_value: clear_color(linearize))
        encoder.begin_render_pass([attachment]) do |pass|
          runs.each do |run|
            case run
            when QuadRenderRun
              pass.set_pipeline(quad_pipeline)
              pass.set_bind_group(0, quad_bind_group)
              pass.set_vertex_buffer(0, run.buffer)
              full_scissor_set = false
              run.ranges.each do |range|
                if clip = range.clip
                  scissor = scissor_bounds(clip, width, height)
                  next unless scissor
                  pass.set_scissor_rect(scissor[0], scissor[1], scissor[2], scissor[3])
                  full_scissor_set = false
                elsif !full_scissor_set
                  pass.set_scissor_rect(0, 0, width, height)
                  full_scissor_set = true
                end
                pass.draw(range.vertex_count, first_vertex: range.first_vertex)
              end
            when ImageRenderRun
              pass.set_pipeline(image_pipeline)
              pass.set_bind_group(0, run.bind_group)
              pass.set_vertex_buffer(0, run.buffer)
              if clip = run.clip
                if scissor = scissor_bounds(clip, width, height)
                  pass.set_scissor_rect(scissor[0], scissor[1], scissor[2], scissor[3])
                  pass.draw(6)
                end
              else
                pass.set_scissor_rect(0, 0, width, height)
                pass.draw(6)
              end
            end
          end
        end
        device.queue.submit(encoder.finish)
      ensure
        bind_groups.each &.release
        buffers.each &.release
        uniform_buffer.release
      end
    end

    # Return a cached texture view for `image`, uploading it on first use.
    # Cache entries pin their `Pixels` so the data pointer cannot be reused
    # while the texture is alive.
    private def cached_image_view(
      device : WGPU::Device,
      image : ImagePaint,
      linearize : Bool,
    ) : WGPU::TextureView
      pixels = image.pixels
      key = ImageCacheKey.new(
        pixels.data.to_unsafe.address,
        pixels.width,
        pixels.height,
        linearize,
        image.tint,
        image.tint_mode,
      )
      if entry = @image_cache[key]?
        @image_cache_order.delete(key)
        @image_cache_order << key
        return entry.view
      end

      texture, view = create_image_texture(device, pixels, linearize, image.tint, image.tint_mode)
      @image_cache[key] = ImageCacheEntry.new(pixels, texture, view)
      @image_cache_order << key
      @image_cache_bytes += pixel_bytes(pixels)
      evict_image_cache(key)
      view
    end

    private def create_image_texture(
      device : WGPU::Device,
      pixels : Pixels,
      linearize : Bool,
      tint : Color?,
      tint_mode : TintMode,
    ) : {WGPU::Texture, WGPU::TextureView}
      source = tint ? pixels.tinted(tint, tint_mode) : pixels
      data = linearize ? linearized_rgba(source.data) : source.data
      texture = device.create_texture(
        pixels.width,
        pixels.height,
        format: LibWGPU::TextureFormat::RGBA8Unorm,
        usage: LibWGPU::TextureUsage::TextureBinding | LibWGPU::TextureUsage::CopyDst,
        label: "crune image texture",
      )
      device.queue.write_texture(texture, data, bytes_per_row: pixels.width * 4)
      {texture, texture.create_view(label: "crune image view")}
    end

    private def evict_image_cache(current : ImageCacheKey) : Nil
      while @image_cache.size > IMAGE_CACHE_MAX_ENTRIES || @image_cache_bytes > IMAGE_CACHE_MAX_BYTES
        key = @image_cache_order.shift?
        break unless key
        if key == current
          @image_cache_order << key
          break
        end

        entry = @image_cache.delete(key)
        next unless entry
        @image_cache_bytes -= pixel_bytes(entry.pixels)
        entry.view.release
        entry.texture.release
      end
    end

    private def clear_image_cache : Nil
      @image_cache.each_value do |entry|
        entry.view.release
        entry.texture.release
      end
      @image_cache.clear
      @image_cache_order.clear
      @image_cache_bytes = 0_i64
    end

    private def pixel_bytes(pixels : Pixels) : Int64
      pixels.width.to_i64 * pixels.height.to_i64 * 4_i64
    end

    private def linearized_rgba(data : Bytes) : Bytes
      linear = data.dup
      index = 0
      while index + 3 < linear.size
        linear[index] = srgb_to_linear_byte(linear[index])
        linear[index + 1] = srgb_to_linear_byte(linear[index + 1])
        linear[index + 2] = srgb_to_linear_byte(linear[index + 2])
        index += 4
      end
      linear
    end

    private def srgb_to_linear_byte(channel : UInt8) : UInt8
      normalized = channel / 255.0
      value = normalized <= 0.04045 ? normalized / 12.92 : ((normalized + 0.055) / 1.055) ** 2.4
      (value * 255.0).round.to_u8
    end

    private def image_vertices(image : ImagePaint) : Array(ImageVertex)
      rect = image.rect
      x0 = rect.x.to_f32
      y0 = rect.y.to_f32
      x1 = rect.right.to_f32
      y1 = rect.bottom.to_f32
      u0 = image.source_x.to_f32
      v0 = image.source_y.to_f32
      u1 = (image.source_x + image.source_width).to_f32
      v1 = (image.source_y + image.source_height).to_f32
      radius = image.radius.to_f32
      opacity = image.opacity.to_f32
      w = rect.width.to_f32
      h = rect.height.to_f32

      vertices = [] of ImageVertex
      vertices << ImageVertex.new(x0, y0, u0, v0, x0, y0, w, h, radius, opacity)
      vertices << ImageVertex.new(x1, y0, u1, v0, x0, y0, w, h, radius, opacity)
      vertices << ImageVertex.new(x1, y1, u1, v1, x0, y0, w, h, radius, opacity)
      vertices << ImageVertex.new(x0, y0, u0, v0, x0, y0, w, h, radius, opacity)
      vertices << ImageVertex.new(x1, y1, u1, v1, x0, y0, w, h, radius, opacity)
      vertices << ImageVertex.new(x0, y1, u0, v1, x0, y0, w, h, radius, opacity)
      vertices
    end

    private def build_batch(quads : Array(Quad), linearize : Bool) : {Array(GpuVertex), Array(DrawRange)}
      vertices = [] of GpuVertex
      ranges = [] of DrawRange

      quads.each do |quad|
        next if quad.clip.try(&.empty?)

        first_vertex = vertices.size
        x0 = quad.rect.x.to_f32
        y0 = quad.rect.y.to_f32
        x1 = quad.rect.right.to_f32
        y1 = quad.rect.bottom.to_f32
        r = color_component(quad.color.r, linearize)
        g = color_component(quad.color.g, linearize)
        b = color_component(quad.color.b, linearize)
        a = (quad.color.a / 255.0).to_f32
        w = quad.rect.width.to_f32
        h = quad.rect.height.to_f32
        radius = quad.radius.to_f32
        stroke = quad.stroke.to_f32

        {% for corner in [{"x0", "y0"}, {"x1", "y0"}, {"x1", "y1"}, {"x0", "y0"}, {"x1", "y1"}, {"x0", "y1"}] %}
          vertices << GpuVertex.new({{corner[0].id}}, {{corner[1].id}}, r, g, b, a, x0, y0, w, h, radius, stroke)
        {% end %}

        if !ranges.empty? && ranges.last.clip == quad.clip
          previous = ranges.pop
          ranges << DrawRange.new(previous.first_vertex, previous.vertex_count + 6, quad.clip)
        else
          ranges << DrawRange.new(first_vertex, 6, quad.clip)
        end
      end

      {vertices, ranges}
    end

    private def scissor_bounds(clip : Rect, width : Int32, height : Int32) : {Int32, Int32, Int32, Int32}?
      x = clip.x.floor.to_i.clamp(0, width)
      y = clip.y.floor.to_i.clamp(0, height)
      right = clip.right.ceil.to_i.clamp(0, width)
      bottom = clip.bottom.ceil.to_i.clamp(0, height)
      return nil if right <= x || bottom <= y

      {x, y, right - x, bottom - y}
    end

    private def clear_color(linearize : Bool) : {Float64, Float64, Float64, Float64}
      {
        color_component(@background.r, linearize).to_f64,
        color_component(@background.g, linearize).to_f64,
        color_component(@background.b, linearize).to_f64,
        @background.a / 255.0,
      }
    end

    private def color_component(channel : UInt8, linearize : Bool) : Float32
      normalized = channel / 255.0
      value =
        if linearize
          normalized <= 0.04045 ? normalized / 12.92 : ((normalized + 0.055) / 1.055) ** 2.4
        else
          normalized
        end
      value.to_f32
    end

    private def surface_srgb? : Bool
      case @surface_format
      when LibWGPU::TextureFormat::RGBA8UnormSrgb,
           LibWGPU::TextureFormat::BGRA8UnormSrgb
        true
      else
        false
      end
    end

    private def create_surface(instance : WGPU::Instance, window : GlfwWindow) : WGPU::Surface
      {% if flag?(:darwin) %}
        none = Pointer(Void).null
        layer = LibObjC.msg_send(LibObjC.get_class("CAMetalLayer"), LibObjC.register_name("layer"), none)
        view = LibObjC.msg_send(LibGLFW.get_cocoa_window(window.handle), LibObjC.register_name("contentView"), none)
        LibObjC.msg_send(view, LibObjC.register_name("setWantsLayer:"), Pointer(Void).new(1_u64))
        LibObjC.msg_send(view, LibObjC.register_name("setLayer:"), layer)
        instance.create_surface(metal_layer: layer)
      {% elsif flag?(:win32) %}
        hwnd = LibGLFW.get_win32_window(window.handle)
        hinstance = LibKernel32.get_module_handle_w(Pointer(UInt16).null)
        if hwnd.null?
          raise "GLFW could not expose a Win32 HWND"
        end
        instance.create_surface(hinstance: hinstance, hwnd: hwnd)
      {% else %}
        wayland_display = LibGLFW.get_wayland_display
        unless wayland_display.null?
          wayland_surface = LibGLFW.get_wayland_window(window.handle)
          unless wayland_surface.null?
            return instance.create_surface(wayland_display: wayland_display, wayland_surface: wayland_surface)
          end
        end

        x11_display = LibGLFW.get_x11_display
        unless x11_display.null?
          x11_window = LibGLFW.get_x11_window(window.handle)
          return instance.create_surface(xlib_display: x11_display, xlib_window: x11_window.to_i)
        end

        raise "GLFW did not expose a Wayland or X11 window handle"
      {% end %}
    end

    private def aligned_bytes_per_row(width : Int32) : Int32
      row_bytes = width * 4
      ((row_bytes + STAGING_ALIGNMENT - 1) // STAGING_ALIGNMENT) * STAGING_ALIGNMENT
    end

    private def read_staging(staging : WGPU::Buffer, width : Int32, height : Int32) : Bytes
      row_bytes = width * 4
      packed = Bytes.new(row_bytes * height)
      padded_row = aligned_bytes_per_row(width)

      staging.map_read do |mapped|
        height.times do |y|
          source = mapped[y * padded_row, row_bytes]
          packed[y * row_bytes, row_bytes].copy_from(source)
        end
      end

      packed
    end
  end
end
