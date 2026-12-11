require "../node"
require "../bitmap_font"
require "../text_painter"

module Crune
  # One axis-aligned, solid-color rectangle ready for batched rasterization.
  # `clip` is in render-target pixels and is enforced by the target backend.
  struct Quad
    getter rect : Rect
    getter color : Color
    getter clip : Rect?

    def initialize(@rect : Rect, @color : Color, @clip : Rect? = nil)
    end
  end

  # Expands a laid-out widget tree into a back-to-front list of colored quads.
  #
  # Coordinates and clipping are emitted in render-target pixels. Passing a
  # `scale` greater than one keeps logical Yoga geometry while rendering text
  # and rectangles at physical HiDPI resolution.
  module QuadBuilder
    def self.build(root : Node, scale : Float64 = 1.0) : Array(Quad)
      factor = scale > 0.0 ? scale : 1.0
      quads = [] of Quad
      append_node(root, quads, factor)
      quads
    end

    private def self.append_node(node : Node, quads : Array(Quad), scale : Float64) : Nil
      clip = node.clip.try { |rect| scale_rect(rect, scale) }
      return if clip.try(&.empty?)

      frame = scale_rect(node.frame, scale)
      append_background(node, frame, clip, quads)
      append_border(node, frame, clip, quads, scale)
      append_focus_ring(node, frame, clip, quads, scale)
      append_label(node, frame, quads, clip, scale)

      node.children.each { |child| append_node(child, quads, scale) }
    end

    private def self.append_background(node : Node, frame : Rect, clip : Rect?, quads : Array(Quad)) : Nil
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

      quads << Quad.new(frame, color, clip)
    end

    private def self.append_border(node : Node, frame : Rect, clip : Rect?, quads : Array(Quad), scale : Float64) : Nil
      thickness = node.style.border_width * scale
      return if thickness <= 0.0

      color = node.style.border_color
      return unless color

      append_outline(frame, thickness, color, clip, quads)
    end

    private def self.append_focus_ring(node : Node, frame : Rect, clip : Rect?, quads : Array(Quad), scale : Float64) : Nil
      return unless node.state.focused && node.role == "button"

      outline = node.style.border_color || node.style.foreground.with_alpha(190)
      inset = Rect.new(
        frame.x + 3.0 * scale,
        frame.y + 3.0 * scale,
        frame.width - 6.0 * scale,
        frame.height - 6.0 * scale,
      )
      return if inset.empty?

      append_outline(inset, 2.0 * scale, outline, clip, quads)
    end

    private def self.append_label(node : Node, frame : Rect, quads : Array(Quad), clip : Rect?, scale : Float64) : Nil
      return unless node.role.in?("text", "button", "text_input")

      text = node.text_for_render
      color = node.text_color_for_render
      text_clip = node.role == "text_input" ? clip.try { |rect| rect.intersect(frame) } || frame : clip
      handled = TextPainter.each_glyph_run(node, scale) do |x, y, width, height, alpha|
        quads << Quad.new(
          Rect.new(x.to_f64, y.to_f64, width.to_f64, height.to_f64),
          color.with_alpha(alpha),
          text_clip,
        )
      end

      unless handled
        append_bitmap_label(node, text, color, quads, text_clip, scale) unless text.empty?
      end

      if caret = node.caret_rect(scale)
        quads << Quad.new(caret, node.style.foreground, text_clip)
      end
    end

    private def self.append_bitmap_label(
      node : Node,
      text : String,
      color : Color,
      quads : Array(Quad),
      clip : Rect?,
      render_scale : Float64,
    ) : Nil
      font_scale = node.style.font_scale
      frame = scale_rect(node.frame, render_scale)
      lines = BitmapFont.lines(text)
      text_width = BitmapFont.width(text, font_scale) * render_scale
      text_height = BitmapFont.height(text, font_scale) * render_scale

      if node.role == "button"
        start_x = frame.x + (frame.width - text_width) / 2.0
        start_y = frame.y + (frame.height - text_height) / 2.0
        lines.each_with_index do |line, index|
          line_width = BitmapFont.line_width(line, font_scale) * render_scale
          x = start_x + (text_width - line_width) / 2.0
          y = start_y + index * BitmapFont.line_advance(font_scale) * render_scale
          append_text_line(line, x, y, font_scale, render_scale, color, clip, quads)
        end
      else
        x = frame.x + node.style.padding * render_scale
        y = frame.y + node.style.padding * render_scale
        lines.each_with_index do |line, index|
          line_y = y + index * BitmapFont.line_advance(font_scale) * render_scale
          append_text_line(line, x, line_y, font_scale, render_scale, color, clip, quads)
        end
      end
    end

    private def self.append_text_line(
      line : String,
      x : Float64,
      y : Float64,
      font_scale : Int32,
      render_scale : Float64,
      color : Color,
      clip : Rect?,
      quads : Array(Quad),
    ) : Nil
      cursor_x = x.round.to_i
      top = y.round.to_i
      advance = (BitmapFont::GLYPH_WIDTH + BitmapFont::GLYPH_GAP) * font_scale * render_scale
      block = font_scale * render_scale

      line.each_char do |char|
        glyph = BitmapFont.rows_for(char)
        glyph.each_with_index do |row, row_index|
          row.each_char_with_index do |bit, column_index|
            next unless bit == '1'

            quads << Quad.new(
              Rect.new(
                (cursor_x + column_index * block).to_f64,
                (top + row_index * block).to_f64,
                block,
                block,
              ),
              color,
              clip,
            )
          end
        end
        cursor_x += advance.round.to_i
      end
    end

    private def self.append_outline(rect : Rect, thickness : Float64, color : Color, clip : Rect?, quads : Array(Quad)) : Nil
      return if rect.empty? || thickness <= 0.0

      max_thickness = Math.min(rect.width, rect.height) / 2.0
      thickness = Math.min(thickness, max_thickness)
      return if thickness <= 0.0

      quads << Quad.new(Rect.new(rect.x, rect.y, rect.width, thickness), color, clip)
      quads << Quad.new(Rect.new(rect.x, rect.bottom - thickness, rect.width, thickness), color, clip)
      quads << Quad.new(Rect.new(rect.x, rect.y + thickness, thickness, rect.height - thickness * 2.0), color, clip)
      quads << Quad.new(Rect.new(rect.right - thickness, rect.y + thickness, thickness, rect.height - thickness * 2.0), color, clip)
    end

    private def self.scale_rect(rect : Rect, scale : Float64) : Rect
      return rect if scale == 1.0
      Rect.new(rect.x * scale, rect.y * scale, rect.width * scale, rect.height * scale)
    end
  end
end
