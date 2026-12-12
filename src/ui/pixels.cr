require "stumpy_png"
require "./float32_compat"
require "nanosvg"
require "./node"

module Crune
  # How an image is fitted into its destination rectangle.
  enum ImageFit
    # Stretch to fill both axes, ignoring aspect ratio.
    Fill
    # Scale uniformly so the whole image is visible (letterboxed).
    Contain
    # Scale uniformly so the image covers the rectangle (cropped).
    Cover
    # Draw at the image's natural size, anchored at the top-left.
    None

    def self.parse(value : ImageFit | Symbol | String) : self
      case value
      when ImageFit
        value
      when Symbol
        case value
        when :fill    then Fill
        when :contain then Contain
        when :cover   then Cover
        when :none    then None
        else
          raise ArgumentError.new("invalid image fit #{value.inspect}; expected :fill, :contain, :cover, or :none")
        end
      else
        case value.downcase
        when "fill"    then Fill
        when "contain" then Contain
        when "cover"   then Cover
        when "none"    then None
        else
          raise ArgumentError.new("invalid image fit #{value.inspect}; expected \"fill\", \"contain\", \"cover\", or \"none\"")
        end
      end
    end
  end

  # An immutable 8-bit RGBA pixel buffer, row-major and top-down.
  #
  # `data` is exposed for rendering and encoding but must be treated as
  # read-only; the GPU image cache keys on the buffer address.
  #
  # Pixels carry no GPU or window dependency, so images can be decoded and
  # inspected in headless tests. Both renderers consume the same buffer.
  struct Pixels
    getter width : Int32
    getter height : Int32
    getter data : Bytes

    def initialize(@width : Int32, @height : Int32, @data : Bytes)
      raise ArgumentError.new("pixel width and height must be positive") if @width < 1 || @height < 1
      expected = @width.to_i64 * @height.to_i64 * 4_i64
      unless @data.size.to_i64 == expected
        raise ArgumentError.new("expected #{expected} RGBA bytes for #{@width}x#{@height}, got #{@data.size}")
      end
    end

    # Build from tightly packed 8-bit RGBA bytes (same layout as `Frame`).
    def self.from_rgba(width : Int32, height : Int32, data : Bytes) : self
      new(width, height, data)
    end

    def self.from_canvas(canvas : StumpyCore::Canvas) : self
      data = Bytes.new(canvas.width * canvas.height * 4)
      offset = 0
      canvas.height.times do |y|
        canvas.width.times do |x|
          rgba = canvas[x, y]
          data[offset] = (rgba.r >> 8).to_u8
          data[offset + 1] = (rgba.g >> 8).to_u8
          data[offset + 2] = (rgba.b >> 8).to_u8
          data[offset + 3] = (rgba.a >> 8).to_u8
          offset += 4
        end
      end
      new(canvas.width, canvas.height, data)
    end

    # Decode any format StumpyPNG understands (PNG).
    def self.from_png(path : String) : self
      from_canvas(StumpyPNG.read(path))
    end

    def self.from_png(io : IO) : self
      from_canvas(StumpyPNG.read(io))
    end

    def self.from_png(bytes : Bytes) : self
      io = IO::Memory.new(bytes)
      from_png(io)
    end

    # SVG uses the bundled pure-Crystal `nanosvg` rasterizer. External
    # rsvg-convert/Inkscape/ImageMagick remain a fallback for documents the
    # bundled parser cannot handle.
    def self.svg_available? : Bool
      true
    end

    # Rasterize an SVG, preferring the bundled rasterizer and falling back to
    # an installed external tool. `width`/`height` request the raster size;
    # omitted axes keep the SVG's natural aspect.
    def self.from_svg(path : String, *, width : Int32? = nil, height : Int32? = nil) : self
      raise ArgumentError.new("SVG file does not exist: #{path}") unless File.file?(path)

      begin
        return rasterize_svg_bundled(path, width, height)
      rescue
        # Fall through to external tools for unsupported SVG features.
      end

      rsvg_args = ["-f", "png"]
      rsvg_args << "-w" << width.to_s if width
      rsvg_args << "-h" << height.to_s if height
      rsvg_args << "-o" << "-" << path

      inkscape_args = [path, "--export-type=png", "--export-filename=-"]
      inkscape_args << "--export-width=#{width}" if width
      inkscape_args << "--export-height=#{height}" if height

      magick_args = [path]
      if width || height
        magick_args << "-resize" << "#{width || ""}x#{height || ""}"
      end
      magick_args << "png:-"

      [{"rsvg-convert", rsvg_args}, {"inkscape", inkscape_args},
       {"magick", magick_args}, {"convert", magick_args}].each do |command, args|
        if pixels = rasterize_svg(command, args)
          return pixels
        end
      end

      raise RuntimeError.new(
        "could not rasterize #{path.inspect}; the bundled parser failed and no external SVG tool is available"
      )
    end

    private def self.rasterize_svg_bundled(path : String, width : Int32?, height : Int32?) : Pixels
      image = NanoSVG.parse_from_file(path)
      intrinsic_width = image.width
      intrinsic_height = image.height
      if intrinsic_width <= 0.0f32 || intrinsic_height <= 0.0f32
        raise ArgumentError.new("SVG #{path.inspect} has no intrinsic size")
      end

      scale =
        if requested_width = width
          if requested_height = height
            Math.min(requested_width / intrinsic_width, requested_height / intrinsic_height)
          else
            requested_width / intrinsic_width
          end
        elsif requested_height = height
          requested_height / intrinsic_height
        else
          1.0
        end

      out_width = width || Math.max(1, (intrinsic_width * scale).round.to_i)
      out_height = height || Math.max(1, (intrinsic_height * scale).round.to_i)
      tx = ((out_width - intrinsic_width * scale) / 2.0).to_f32
      ty = ((out_height - intrinsic_height * scale) / 2.0).to_f32
      data = NanoSVG::Rasterizer.rasterize(
        image,
        tx,
        ty,
        scale.to_f32,
        out_width,
        out_height,
      )
      new(out_width, out_height, data.dup)
    end

    private def self.rasterize_svg(command : String, args : Array(String)) : Pixels?
      output = IO::Memory.new
      status = Process.run(command, args, output: output, error: Process::Redirect::Close)
      return nil unless status.success?
      bytes = output.to_slice
      return nil if bytes.empty?
      from_png(bytes)
    rescue IO::Error
      nil
    end

    private def self.executable?(name : String) : Bool
      path = ENV["PATH"]?
      return false unless path
      path.split(':').any? do |directory|
        next false if directory.empty?
        candidate = File.join(directory, name)
        begin
          File.file?(candidate) && File::Info.executable?(candidate)
        rescue IO::Error
          false
        end
      end
    end

    # A uniform-color buffer, useful for generated icons and tests.
    def self.solid(width : Int32, height : Int32, color : Color) : self
      data = Bytes.new(width * height * 4)
      offset = 0
      (width * height).times do
        data[offset] = color.r
        data[offset + 1] = color.g
        data[offset + 2] = color.b
        data[offset + 3] = color.a
        offset += 4
      end
      new(width, height, data)
    end

    # Fill a rectangle inside a copy of this buffer. Values outside the image
    # are ignored, so callers can tile or generate assets incrementally.
    def with_rect(x : Int32, y : Int32, width : Int32, height : Int32, color : Color) : self
      copy = data.dup
      x0 = Math.max(0, x)
      y0 = Math.max(0, y)
      x1 = Math.min(self.width, x + width)
      y1 = Math.min(self.height, y + height)
      (y0...y1).each do |py|
        (x0...x1).each do |px|
          offset = (py * self.width + px) * 4
          copy[offset] = color.r
          copy[offset + 1] = color.g
          copy[offset + 2] = color.b
          copy[offset + 3] = color.a
        end
      end
      Pixels.new(@width, @height, copy)
    end

    # Apply an icon tint, returning a new buffer.
    def tinted(tint : Color, mode : TintMode = TintMode::Multiply) : self
      copy = data.dup
      offset = 0
      while offset + 3 < copy.size
        color = Color.new(copy[offset], copy[offset + 1], copy[offset + 2], copy[offset + 3])
        tinted = color.tinted(tint, mode)
        copy[offset] = tinted.r
        copy[offset + 1] = tinted.g
        copy[offset + 2] = tinted.b
        copy[offset + 3] = tinted.a
        offset += 4
      end
      Pixels.new(@width, @height, copy)
    end

    def pixel(x : Int32, y : Int32) : Color
      unless 0 <= x < @width && 0 <= y < @height
        raise IndexError.new("pixel (#{x}, #{y}) is outside #{@width}x#{@height} pixels")
      end
      offset = (y * @width + x) * 4
      Color.new(@data[offset], @data[offset + 1], @data[offset + 2], @data[offset + 3])
    end

    # Bilinear sample at normalized coordinates. (0, 0) is the top-left edge and
    # (1, 1) the bottom-right edge; coordinates outside that range clamp to the
    # edge pixels.
    def sample(u : Float64, v : Float64) : Color
      return Color::TRANSPARENT if @width < 1 || @height < 1
      return pixel(0, 0) if @width == 1 && @height == 1

      fx = (u.clamp(0.0, 1.0) * @width - 0.5).clamp(0.0, (@width - 1).to_f64)
      fy = (v.clamp(0.0, 1.0) * @height - 0.5).clamp(0.0, (@height - 1).to_f64)
      x0 = fx.floor.to_i
      y0 = fy.floor.to_i
      x1 = Math.min(x0 + 1, @width - 1)
      y1 = Math.min(y0 + 1, @height - 1)
      tx = fx - x0
      ty = fy - y0

      c00 = pixel(x0, y0)
      c10 = pixel(x1, y0)
      c01 = pixel(x0, y1)
      c11 = pixel(x1, y1)

      r = blend_channel(c00.r, c10.r, c01.r, c11.r, tx, ty)
      g = blend_channel(c00.g, c10.g, c01.g, c11.g, tx, ty)
      b = blend_channel(c00.b, c10.b, c01.b, c11.b, tx, ty)
      a = blend_channel(c00.a, c10.a, c01.a, c11.a, tx, ty)
      Color.new(r, g, b, a)
    end

    # Scale to a new size with bilinear filtering.
    def scaled(width : Int32, height : Int32) : self
      raise ArgumentError.new("scaled size must be positive") if width < 1 || height < 1
      data = Bytes.new(width * height * 4)
      offset = 0
      height.times do |y|
        v = (y + 0.5) / height
        width.times do |x|
          color = sample((x + 0.5) / width, v)
          data[offset] = color.r
          data[offset + 1] = color.g
          data[offset + 2] = color.b
          data[offset + 3] = color.a
          offset += 4
        end
      end
      new(width, height, data)
    end

    # Destination rectangle and source sampling window for `ImageFit`.
    # Returned source bounds are normalized (0..1) and may exceed that range for
    # `Cover`, where the image is cropped.
    def self.fit_rect(
      destination : Rect,
      image_width : Int32,
      image_height : Int32,
      fit : ImageFit,
    ) : {Rect, Float64, Float64, Float64, Float64}
      if destination.empty? || image_width < 1 || image_height < 1
        return {destination, 0.0, 0.0, 0.0, 0.0}
      end

      case fit
      when ImageFit::Fill
        {destination, 0.0, 0.0, 1.0, 1.0}
      when ImageFit::None
        width = Math.min(image_width.to_f64, destination.width)
        height = Math.min(image_height.to_f64, destination.height)
        rect = Rect.new(destination.x, destination.y, width, height)
        {rect, 0.0, 0.0, width / image_width, height / image_height}
      when ImageFit::Contain
        scale = Math.min(destination.width / image_width, destination.height / image_height)
        width = image_width * scale
        height = image_height * scale
        rect = Rect.new(
          destination.x + (destination.width - width) / 2.0,
          destination.y + (destination.height - height) / 2.0,
          width,
          height,
        )
        {rect, 0.0, 0.0, 1.0, 1.0}
      when ImageFit::Cover
        scale = Math.max(destination.width / image_width, destination.height / image_height)
        width = image_width * scale
        height = image_height * scale
        rect = Rect.new(
          destination.x + (destination.width - width) / 2.0,
          destination.y + (destination.height - height) / 2.0,
          width,
          height,
        )
        # The visible part of the image, in normalized coordinates.
        visible_w = destination.width / width
        visible_h = destination.height / height
        {destination, (1.0 - visible_w) / 2.0, (1.0 - visible_h) / 2.0, visible_w, visible_h}
      else
        {destination, 0.0, 0.0, 1.0, 1.0}
      end
    end

    def save_png(path : String) : Nil
      directory = File.dirname(path)
      Dir.mkdir_p(directory) unless directory.empty? || Dir.exists?(directory)
      canvas = StumpyCore::Canvas.new(@width, @height)
      @height.times do |y|
        @width.times do |x|
          color = pixel(x, y)
          canvas.set(
            x,
            y,
            StumpyCore::RGBA.new(
              color.r.to_u16 * 257_u16,
              color.g.to_u16 * 257_u16,
              color.b.to_u16 * 257_u16,
              color.a.to_u16 * 257_u16,
            ),
          )
        end
      end
      StumpyPNG.write(canvas, path, bit_depth: 8, color_type: :rgb_alpha)
    end

    def to_png : Bytes
      io = IO::Memory.new
      canvas = StumpyCore::Canvas.new(@width, @height)
      @height.times do |y|
        @width.times do |x|
          color = pixel(x, y)
          canvas.set(
            x,
            y,
            StumpyCore::RGBA.new(
              color.r.to_u16 * 257_u16,
              color.g.to_u16 * 257_u16,
              color.b.to_u16 * 257_u16,
              color.a.to_u16 * 257_u16,
            ),
          )
        end
      end
      StumpyPNG.write(canvas, io, bit_depth: 8, color_type: :rgb_alpha)
      io.to_slice
    end

    private def blend_channel(c00 : UInt8, c10 : UInt8, c01 : UInt8, c11 : UInt8, tx : Float64, ty : Float64) : Int32
      top = c00.to_f64 + (c10.to_f64 - c00.to_f64) * tx
      bottom = c01.to_f64 + (c11.to_f64 - c01.to_f64) * tx
      (top + (bottom - top) * ty).round.to_i.clamp(0, 255)
    end
  end
end
