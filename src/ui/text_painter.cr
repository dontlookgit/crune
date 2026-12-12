require "./bitmap_font"
require "./text_metrics"

module Crune
  # Shared positioning logic for real-font glyph runs. Coordinates are emitted
  # in render-target pixels: layout coordinates are scaled by `scale` and glyphs
  # are rasterized at the resulting physical pixel size. This keeps Yoga in
  # logical pixels while text stays sharp on HiDPI framebuffers.
  #
  # Returns false when no font resolves for the node style, allowing renderers
  # to keep the original 5x7 bitmap fallback.
  module TextPainter
    def self.each_glyph_run(node : Node, scale : Float64 = 1.0, &) : Bool
      return false unless node.draws_label?

      font = TextMetrics.font_for(node.style)
      return false unless font

      factor = scale > 0.0 ? scale : 1.0
      style = node.style
      size = Math.max(1, (TextMetrics.pixel_size(style) * factor).round.to_i)
      text = node.text_for_render
      lines = BitmapFont.lines(text)
      line_height = font.line_height(size)
      spacing = style.letter_spacing * factor
      block_width = lines.max_of { |line| font.measure_width(line, size, spacing) }
      block_height = lines.size.to_f64 * line_height
      frame_x = node.frame.x * factor
      frame_y = node.frame.y * factor
      frame_width = node.frame.width * factor
      frame_height = node.frame.height * factor
      padding = style.content_inset * factor
      label_offset = node.label_offset_x * factor
      content_width = Math.max(0.0, frame_width - padding * 2.0 - label_offset)

      start_x, start_y =
        if node.role == "button"
          {
            frame_x + (frame_width - block_width) / 2.0,
            frame_y + (frame_height - block_height) / 2.0,
          }
        else
          {
            frame_x + padding + label_offset,
            frame_y + padding,
          }
        end

      lines.each_with_index do |line, index|
        line_width = font.measure_width(line, size, spacing)
        line_x =
          if node.role == "button"
            start_x + (block_width - line_width) / 2.0
          else
            case style.text_align
            when .center?
              start_x + (content_width - line_width) / 2.0
            when .end?
              start_x + content_width - line_width
            else
              start_x
            end
          end
        baseline = start_y + font.ascent(size) + index.to_f64 * line_height

        font.each_glyph_run(line, size, line_x, baseline, spacing) do |x, y, width, height, alpha|
          yield x, y, width, height, alpha
        end
      end

      true
    end
  end
end
