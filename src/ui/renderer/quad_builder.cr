require "../node"
require "../bitmap_font"
require "../text_painter"

module Crune
  # One axis-aligned, solid-color rectangle ready for batched rasterization.
  struct Quad
    getter rect : Rect
    getter color : Color

    def initialize(@rect : Rect, @color : Color)
    end
  end

  # Expands a laid-out widget tree into a back-to-front list of colored quads.
  #
  # Graphics backends can then issue a single batch. Borders, focus rings, and
  # bitmap text are expressed as rectangles, keeping the GPU shader tiny and the
  # software/GPU visual models aligned.
  module QuadBuilder
    def self.build(root : Node) : Array(Quad)
      quads = [] of Quad
      append_node(root, quads)
      quads
    end

    private def self.append_node(node : Node, quads : Array(Quad)) : Nil
      append_background(node, quads)
      append_border(node, quads)
      append_focus_ring(node, quads)
      append_label(node, quads)

      node.children.each { |child| append_node(child, quads) }
    end

    private def self.append_background(node : Node, quads : Array(Quad)) : Nil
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

      quads << Quad.new(node.frame, color)
    end

    private def self.append_border(node : Node, quads : Array(Quad)) : Nil
      thickness = node.style.border_width
      return if thickness <= 0.0

      color = node.style.border_color
      return unless color

      append_outline(node.frame, thickness, color, quads)
    end

    private def self.append_focus_ring(node : Node, quads : Array(Quad)) : Nil
      return unless node.state.focused && node.role == "button"

      outline = node.style.border_color || node.style.foreground.with_alpha(190)
      inset = Rect.new(
        node.frame.x + 3.0,
        node.frame.y + 3.0,
        node.frame.width - 6.0,
        node.frame.height - 6.0,
      )
      return if inset.empty?

      append_outline(inset, 2.0, outline, quads)
    end

    private def self.append_label(node : Node, quads : Array(Quad)) : Nil
      return unless node.role == "text" || node.role == "button"
      return if node.label.empty?

      handled = TextPainter.each_glyph_run(node) do |x, y, width, height, alpha|
        quads << Quad.new(
          Rect.new(x.to_f64, y.to_f64, width.to_f64, height.to_f64),
          node.style.foreground.with_alpha(alpha),
        )
      end
      return if handled

      scale = node.style.font_scale
      lines = BitmapFont.lines(node.label)
      text_width = BitmapFont.width(node.label, scale)
      text_height = BitmapFont.height(node.label, scale)
      color = node.style.foreground

      if node.role == "button"
        start_x = node.frame.x + (node.frame.width - text_width) / 2.0
        start_y = node.frame.y + (node.frame.height - text_height) / 2.0
        lines.each_with_index do |line, index|
          line_width = BitmapFont.line_width(line, scale)
          x = start_x + (text_width - line_width) / 2.0
          y = start_y + index * BitmapFont.line_advance(scale)
          append_text_line(line, x, y, scale, color, quads)
        end
      else
        x = node.frame.x + node.style.padding
        y = node.frame.y + node.style.padding
        lines.each_with_index do |line, index|
          append_text_line(line, x, y + index * BitmapFont.line_advance(scale), scale, color, quads)
        end
      end
    end

    private def self.append_text_line(
      line : String,
      x : Float64,
      y : Float64,
      scale : Int32,
      color : Color,
      quads : Array(Quad),
    ) : Nil
      cursor_x = x.round.to_i
      top = y.round.to_i
      advance = (BitmapFont::GLYPH_WIDTH + BitmapFont::GLYPH_GAP) * scale

      line.each_char do |char|
        glyph = BitmapFont.rows_for(char)
        glyph.each_with_index do |row, row_index|
          row.each_char_with_index do |bit, column_index|
            next unless bit == '1'

            quads << Quad.new(
              Rect.new(
                (cursor_x + column_index * scale).to_f64,
                (top + row_index * scale).to_f64,
                scale.to_f64,
                scale.to_f64,
              ),
              color,
            )
          end
        end
        cursor_x += advance
      end
    end

    private def self.append_outline(rect : Rect, thickness : Float64, color : Color, quads : Array(Quad)) : Nil
      return if rect.empty? || thickness <= 0.0

      max_thickness = Math.min(rect.width, rect.height) / 2.0
      thickness = Math.min(thickness, max_thickness)
      return if thickness <= 0.0

      quads << Quad.new(Rect.new(rect.x, rect.y, rect.width, thickness), color)
      quads << Quad.new(Rect.new(rect.x, rect.bottom - thickness, rect.width, thickness), color)
      quads << Quad.new(Rect.new(rect.x, rect.y + thickness, thickness, rect.height - thickness * 2.0), color)
      quads << Quad.new(Rect.new(rect.right - thickness, rect.y + thickness, thickness, rect.height - thickness * 2.0), color)
    end
  end
end
