require "./bitmap_font"
require "./text_metrics"

module Crune
  # Shared positioning logic for real-font glyph runs. Returns false when no
  # font is registered for the node style, allowing renderers to keep the
  # original 5x7 bitmap path.
  module TextPainter
    def self.each_glyph_run(node : Node, &) : Bool
      return false unless node.role == "text" || node.role == "button"

      font = TextMetrics.font_for(node.style)
      return false unless font

      style = node.style
      size = TextMetrics.pixel_size(style)
      lines = BitmapFont.lines(node.label)
      line_height = font.line_height(size)
      block_width = font.measure_width(node.label, size)
      block_height = lines.size.to_f64 * line_height

      start_x, start_y =
        if node.role == "button"
          {
            node.frame.x + (node.frame.width - block_width) / 2.0,
            node.frame.y + (node.frame.height - block_height) / 2.0,
          }
        else
          {
            node.frame.x + style.padding,
            node.frame.y + style.padding,
          }
        end

      lines.each_with_index do |line, index|
        line_width = font.measure_width(line, size)
        line_x =
          if node.role == "button"
            start_x + (block_width - line_width) / 2.0
          else
            start_x
          end
        baseline = start_y + font.ascent(size) + index.to_f64 * line_height

        font.each_glyph_run(line, size, line_x, baseline) do |x, y, width, height, alpha|
          yield x, y, width, height, alpha
        end
      end

      true
    end
  end
end
