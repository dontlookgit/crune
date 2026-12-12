require "stumpy_png"
require "./node"
require "./layout"
require "./bitmap_font"
require "./text_painter"
require "./renderer/quad_builder"

module Crune
  # The backend-independent result of a headless render.
  class Frame
    getter width : Int32
    getter height : Int32
    getter canvas : StumpyCore::Canvas

    def initialize(@canvas : StumpyCore::Canvas)
      @width = canvas.width
      @height = canvas.height
    end

    # Write an 8-bit RGBA PNG, creating parent directories when needed.
    def save_png(path : String) : Nil
      directory = File.dirname(path)
      Dir.mkdir_p(directory) unless directory.empty? || Dir.exists?(directory)
      StumpyPNG.write(@canvas, path, bit_depth: 8, color_type: :rgb_alpha)
    end

    # Encode as an 8-bit RGBA PNG in memory, e.g. for agent transports.
    def to_png : Bytes
      io = IO::Memory.new
      StumpyPNG.write(@canvas, io, bit_depth: 8, color_type: :rgb_alpha)
      io.to_slice
    end

    def pixel(x : Int32, y : Int32) : Color
      unless @canvas.includes_pixel?(x, y)
        raise IndexError.new("pixel (#{x}, #{y}) is outside #{@width}x#{@height} frame")
      end

      rgba = @canvas[x, y]
      Color.new(rgba.r >> 8, rgba.g >> 8, rgba.b >> 8, rgba.a >> 8)
    end

    # Build a frame from tightly packed 8-bit RGBA pixels. This is the bridge
    # used by GPU backends after stripping WebGPU's staging-buffer row padding.
    def self.from_rgba(width : Int32, height : Int32, pixels : Bytes) : self
      expected = width.to_i64 * height.to_i64 * 4_i64
      unless pixels.size == expected
        raise ArgumentError.new("expected #{expected} RGBA bytes for #{width}x#{height}, got #{pixels.size}")
      end

      canvas = StumpyCore::Canvas.new(width, height)
      offset = 0
      height.times do |y|
        width.times do |x|
          r = pixels[offset].to_u16 * 257_u16
          g = pixels[offset + 1].to_u16 * 257_u16
          b = pixels[offset + 2].to_u16 * 257_u16
          a = pixels[offset + 3].to_u16 * 257_u16
          canvas.set(x, y, StumpyCore::RGBA.new(r, g, b, a))
          offset += 4
        end
      end
      new(canvas)
    end
  end

  # Interface implemented by `WgpuRenderer` and `SoftwareRenderer`. Backends
  # return a CPU-readable `Frame` so PNG export and screenshot tests remain
  # identical across GPU and software paths.
  abstract class Renderer
    abstract def render(root : Node, viewport : Size) : Frame

    # Release cached backend resources. Software rendering has nothing to do;
    # GPU backends override this.
    def close : Nil
    end
  end

  # A pure-Crystal rasterizer for `QuadBuilder` output. It paints the same quad
  # list as `WgpuRenderer` at 1x: plain quads are filled pixel-exactly and
  # rounded/stroked quads use the shared signed-distance coverage. PNG encoding
  # is handled by stumpy_png.
  class SoftwareRenderer < Renderer
    getter background : Color

    def initialize(@background : Color = Color.from_hex("#FFFFFF"))
    end

    def render(root : Node, viewport : Size) : Frame
      width = viewport.width.round.to_i
      height = viewport.height.round.to_i
      if width < 1 || height < 1
        raise ArgumentError.new("viewport must be at least 1x1, got #{width}x#{height}")
      end

      canvas = StumpyCore::Canvas.new(width, height, rgba(@background))
      QuadBuilder.build(root, 1.0).each { |op| draw_op(canvas, op) }
      Frame.new(canvas)
    end

    private def draw_op(canvas : StumpyCore::Canvas, op : PaintOp) : Nil
      case op
      when Quad
        draw_quad(canvas, op)
      when ImagePaint
        draw_image(canvas, op)
      end
    end

    private def draw_image(canvas : StumpyCore::Canvas, image : ImagePaint) : Nil
      destination = image.rect
      return if destination.empty?

      left = Math.max(destination.x.floor.to_i, 0)
      top = Math.max(destination.y.floor.to_i, 0)
      right = Math.min(destination.right.ceil.to_i, canvas.width)
      bottom = Math.min(destination.bottom.ceil.to_i, canvas.height)
      if clip = image.clip
        clip_left, clip_top, clip_right, clip_bottom = pixel_bounds(clip)
        left = Math.max(left, clip_left)
        top = Math.max(top, clip_top)
        right = Math.min(right, clip_right)
        bottom = Math.min(bottom, clip_bottom)
      end
      return if right <= left || bottom <= top

      pixels = image.pixels
      if image.tint.nil? && image.radius <= 0.0 && image.opacity >= 1.0 &&
         image.source_x == 0.0 && image.source_y == 0.0 &&
         image.source_width == 1.0 && image.source_height == 1.0 &&
         (destination.x - destination.x.round).abs < 0.001 &&
         (destination.y - destination.y.round).abs < 0.001 &&
         (destination.width - pixels.width).abs < 0.01 &&
         (destination.height - pixels.height).abs < 0.01
        draw_image_nearest(canvas, image, left, top, right, bottom)
        return
      end

      mask = image.radius > 0.0 ? Quad.new(destination, Color::WHITE, nil, image.radius) : nil

      (top...bottom).each do |pixel_y|
        (left...right).each do |pixel_x|
          u = image.source_x + ((pixel_x + 0.5 - destination.x) / destination.width) * image.source_width
          v = image.source_y + ((pixel_y + 0.5 - destination.y) / destination.height) * image.source_height
          color = image.pixels.sample(u, v)
          next if color.a == 0

          if tint = image.tint
            color = color.tinted(tint, image.tint_mode)
          end
          color = color.fade(image.opacity)
          if mask
            coverage = mask.coverage(pixel_x + 0.5, pixel_y + 0.5)
            next if coverage <= 0.0
            color = color.fade(coverage)
          end

          if color.a == 255
            canvas.set(pixel_x, pixel_y, rgba(color))
          else
            canvas.set(pixel_x, pixel_y, rgba(color).over(canvas.get(pixel_x, pixel_y)))
          end
        end
      end
    end

    private def draw_image_nearest(
      canvas : StumpyCore::Canvas,
      image : ImagePaint,
      left : Int32,
      top : Int32,
      right : Int32,
      bottom : Int32,
    ) : Nil
      pixels = image.pixels
      destination = image.rect

      (top...bottom).each do |pixel_y|
        source_y = (pixel_y + 0.5 - destination.y).floor.to_i.clamp(0, pixels.height - 1)
        (left...right).each do |pixel_x|
          source_x = (pixel_x + 0.5 - destination.x).floor.to_i.clamp(0, pixels.width - 1)
          color = pixels.pixel(source_x, source_y)
          next if color.a == 0
          if color.a == 255
            canvas.set(pixel_x, pixel_y, rgba(color))
          else
            canvas.set(pixel_x, pixel_y, rgba(color).over(canvas.get(pixel_x, pixel_y)))
          end
        end
      end
    end

    private def draw_quad(canvas : StumpyCore::Canvas, quad : Quad) : Nil
      return if quad.clip.try(&.empty?)

      if quad.shaped?
        fill_shaped(canvas, quad)
      else
        left, top, right, bottom = pixel_bounds(quad.rect)
        fill_pixel_rect(canvas, left, top, right - left, bottom - top, quad.color, quad.clip)
      end
    end

    private def fill_shaped(canvas : StumpyCore::Canvas, quad : Quad) : Nil
      left = Math.max(quad.rect.x.floor.to_i, 0)
      top = Math.max(quad.rect.y.floor.to_i, 0)
      right = Math.min(quad.rect.right.ceil.to_i, canvas.width)
      bottom = Math.min(quad.rect.bottom.ceil.to_i, canvas.height)
      if clip = quad.clip
        clip_left, clip_top, clip_right, clip_bottom = pixel_bounds(clip)
        left = Math.max(left, clip_left)
        top = Math.max(top, clip_top)
        right = Math.min(right, clip_right)
        bottom = Math.min(bottom, clip_bottom)
      end
      return if right <= left || bottom <= top

      radius = quad.effective_radius
      stroke = quad.stroke
      integer_rect = integer_quad?(quad.rect)
      band = Math.max(1, (stroke + 2.0).ceil.to_i)

      (top...bottom).each do |pixel_y|
        y_center = pixel_y + 0.5

        if stroke <= 0.0
          # Fully interior rows of an integer-aligned filled rounded box are
          # opaque across the whole clipped span; skip the SDF for them.
          if integer_rect && y_center >= quad.rect.y + radius && y_center <= quad.rect.bottom - radius
            fill_span(canvas, pixel_y, left, right, quad.color)
          else
            fill_shaped_row(canvas, quad, pixel_y, left, right)
          end
        else
          # Corner and horizontal-border rows need the full SDF; middle rows
          # only have coverage in narrow bands near the left/right edges.
          if y_center < quad.rect.y + radius + band || y_center > quad.rect.bottom - radius - band
            fill_shaped_row(canvas, quad, pixel_y, left, right)
          elsif right - left <= band * 2
            fill_shaped_row(canvas, quad, pixel_y, left, right)
          else
            fill_shaped_row(canvas, quad, pixel_y, left, left + band)
            fill_shaped_row(canvas, quad, pixel_y, right - band, right)
          end
        end
      end
    end

    private def fill_shaped_row(
      canvas : StumpyCore::Canvas,
      quad : Quad,
      pixel_y : Int32,
      x_start : Int32,
      x_end : Int32,
    ) : Nil
      return if x_end <= x_start
      (x_start...x_end).each do |pixel_x|
        coverage = quad.coverage(pixel_x + 0.5, pixel_y + 0.5)
        next if coverage <= 0.0

        if coverage >= 1.0 && quad.color.a == 255
          canvas.set(pixel_x, pixel_y, rgba(quad.color))
        else
          color = coverage >= 1.0 ? quad.color : quad.color.fade(coverage)
          canvas.set(pixel_x, pixel_y, rgba(color).over(canvas.get(pixel_x, pixel_y)))
        end
      end
    end

    private def fill_span(
      canvas : StumpyCore::Canvas,
      pixel_y : Int32,
      x_start : Int32,
      x_end : Int32,
      color : Color,
    ) : Nil
      return if x_end <= x_start
      source = rgba(color)
      if color.a == 255
        canvas.pixels.fill(source, pixel_y * canvas.width + x_start, x_end - x_start)
      else
        (x_start...x_end).each do |pixel_x|
          canvas.set(pixel_x, pixel_y, source.over(canvas.get(pixel_x, pixel_y)))
        end
      end
    end

    private def integer_quad?(rect : Rect) : Bool
      (rect.x - rect.x.round).abs < 1e-6 &&
        (rect.y - rect.y.round).abs < 1e-6 &&
        (rect.right - rect.right.round).abs < 1e-6 &&
        (rect.bottom - rect.bottom.round).abs < 1e-6
    end

    private def fill_pixel_rect(canvas : StumpyCore::Canvas, x : Int32, y : Int32, width : Int32, height : Int32, color : Color, clip : Rect? = nil) : Nil
      return if width <= 0 || height <= 0

      clipped_left = Math.max(x, 0)
      clipped_top = Math.max(y, 0)
      clipped_right = Math.min(x + width, canvas.width)
      clipped_bottom = Math.min(y + height, canvas.height)

      if clip
        clip_left, clip_top, clip_right, clip_bottom = pixel_bounds(clip)
        clipped_left = Math.max(clipped_left, clip_left)
        clipped_top = Math.max(clipped_top, clip_top)
        clipped_right = Math.min(clipped_right, clip_right)
        clipped_bottom = Math.min(clipped_bottom, clip_bottom)
      end
      return if clipped_right <= clipped_left || clipped_bottom <= clipped_top

      source = rgba(color)
      if color.a == 255
        (clipped_top...clipped_bottom).each do |pixel_y|
          canvas.pixels.fill(source, pixel_y * canvas.width + clipped_left, clipped_right - clipped_left)
        end
        return
      end

      (clipped_top...clipped_bottom).each do |pixel_y|
        (clipped_left...clipped_right).each do |pixel_x|
          canvas.set(pixel_x, pixel_y, source.over(canvas.get(pixel_x, pixel_y)))
        end
      end
    end

    private def pixel_bounds(rect : Rect) : {Int32, Int32, Int32, Int32}
      left = rect.x.round.to_i
      top = rect.y.round.to_i
      right = (rect.x + rect.width).round.to_i
      bottom = (rect.y + rect.height).round.to_i
      {left, top, right, bottom}
    end

    private def rgba(color : Color) : StumpyCore::RGBA
      StumpyCore::RGBA.new(
        color.r.to_u16 * 257_u16,
        color.g.to_u16 * 257_u16,
        color.b.to_u16 * 257_u16,
        color.a.to_u16 * 257_u16,
      )
    end
  end
end
