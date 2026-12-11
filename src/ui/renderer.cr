require "stumpy_png"
require "./node"
require "./layout"
require "./bitmap_font"
require "./text_painter"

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

  # A small software rasterizer for colored rectangles, borders, focus rings,
  # and 5x7 placeholder text. PNG encoding is handled by stumpy_png.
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
      draw_node(canvas, root)
      Frame.new(canvas)
    end

    private def draw_node(canvas : StumpyCore::Canvas, node : Node) : Nil
      draw_background(canvas, node)
      draw_border(canvas, node)
      draw_focus_ring(canvas, node)
      draw_label(canvas, node)

      node.children.each { |child| draw_node(canvas, child) }
    end

    private def draw_background(canvas : StumpyCore::Canvas, node : Node) : Nil
      base = node.style.background
      return unless base

      color =
        if node.state.pressed
          base.darken(0.16)
        elsif node.state.hovered
          base.lighten(0.08)
        else
          base
        end

      fill_rect(canvas, node.frame, color, node.clip)
    end

    private def draw_border(canvas : StumpyCore::Canvas, node : Node) : Nil
      width = node.style.border_width.round.to_i
      return if width <= 0

      color = node.style.border_color
      return unless color

      draw_outline(canvas, node.frame, width, color, node.clip)
    end

    private def draw_focus_ring(canvas : StumpyCore::Canvas, node : Node) : Nil
      return unless node.state.focused && node.role == "button"

      outline = node.style.border_color || node.style.foreground.with_alpha(190)
      inset = node.frame
      inset = Rect.new(inset.x + 3.0, inset.y + 3.0, inset.width - 6.0, inset.height - 6.0)
      return if inset.empty?

      draw_outline(canvas, inset, 2, outline, node.clip)
    end

    private def draw_label(canvas : StumpyCore::Canvas, node : Node) : Nil
      return unless node.role.in?("text", "button", "text_input")

      text = node.text_for_render
      color = node.text_color_for_render
      text_clip = node.role == "text_input" ? node.clip.try { |rect| rect.intersect(node.frame) } || node.frame : node.clip
      handled = TextPainter.each_glyph_run(node) do |x, y, width, height, alpha|
        fill_pixel_rect(canvas, x, y, width, height, color.with_alpha(alpha), text_clip)
      end

      unless handled
        draw_bitmap_label(canvas, node, text, color, text_clip) unless text.empty?
      end

      if caret = node.caret_rect(1.0)
        fill_rect(canvas, caret, node.style.foreground, text_clip)
      end
    end

    private def draw_bitmap_label(canvas : StumpyCore::Canvas, node : Node, text : String, color : Color, clip : Rect?) : Nil
      scale = node.style.font_scale
      lines = BitmapFont.lines(text)
      text_width = BitmapFont.width(text, scale)
      text_height = BitmapFont.height(text, scale)

      if node.role == "button"
        start_x = node.frame.x + (node.frame.width - text_width) / 2.0
        start_y = node.frame.y + (node.frame.height - text_height) / 2.0
        lines.each_with_index do |line, index|
          line_width = BitmapFont.line_width(line, scale)
          x = start_x + (text_width - line_width) / 2.0
          y = start_y + index * BitmapFont.line_advance(scale)
          draw_text_line(canvas, line, x, y, scale, color, clip)
        end
      else
        x = node.frame.x + node.style.padding
        y = node.frame.y + node.style.padding
        lines.each_with_index do |line, index|
          draw_text_line(canvas, line, x, y + index * BitmapFont.line_advance(scale), scale, color, clip)
        end
      end
    end

    private def draw_text_line(
      canvas : StumpyCore::Canvas,
      line : String,
      x : Float64,
      y : Float64,
      scale : Int32,
      color : Color,
      clip : Rect?,
    ) : Nil
      cursor_x = x.round.to_i
      top = y.round.to_i
      advance = (BitmapFont::GLYPH_WIDTH + BitmapFont::GLYPH_GAP) * scale

      line.each_char do |char|
        rows = BitmapFont.rows_for(char)
        rows.each_with_index do |row, row_index|
          row.each_char_with_index do |bit, column_index|
            next unless bit == '1'

            pixel_x = cursor_x + column_index * scale
            pixel_y = top + row_index * scale
            fill_pixel_block(canvas, pixel_x, pixel_y, scale, scale, color, clip)
          end
        end
        cursor_x += advance
      end
    end

    private def draw_outline(canvas : StumpyCore::Canvas, rect : Rect, thickness : Int32, color : Color, clip : Rect?) : Nil
      left, top, right, bottom = pixel_bounds(rect)
      return if right <= left || bottom <= top

      thickness = Math.min(thickness, Math.min(right - left, bottom - top))
      fill_pixel_rect(canvas, left, top, right - left, thickness, color, clip)
      fill_pixel_rect(canvas, left, bottom - thickness, right - left, thickness, color, clip)
      fill_pixel_rect(canvas, left, top + thickness, thickness, bottom - top - thickness * 2, color, clip)
      fill_pixel_rect(canvas, right - thickness, top + thickness, thickness, bottom - top - thickness * 2, color, clip)
    end

    private def fill_rect(canvas : StumpyCore::Canvas, rect : Rect, color : Color, clip : Rect? = nil) : Nil
      left, top, right, bottom = pixel_bounds(rect)
      fill_pixel_rect(canvas, left, top, right - left, bottom - top, color, clip)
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
      (clipped_top...clipped_bottom).each do |pixel_y|
        (clipped_left...clipped_right).each do |pixel_x|
          canvas.set(pixel_x, pixel_y, source.over(canvas.get(pixel_x, pixel_y)))
        end
      end
    end

    private def fill_pixel_block(canvas : StumpyCore::Canvas, x : Int32, y : Int32, width : Int32, height : Int32, color : Color, clip : Rect? = nil) : Nil
      fill_pixel_rect(canvas, x, y, width, height, color, clip)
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
