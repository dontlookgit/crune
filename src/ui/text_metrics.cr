require "./fonts"
require "./bitmap_font"
require "./node"

module Crune
  # Font-aware text measurement with exact BitmapFont fallback behavior.
  module TextMetrics
    def self.font_for(style : Style) : Font?
      Fonts.resolve(style.font_family, style.font_weight)
    end

    def self.pixel_size(style : Style) : Int32
      Math.max(1, style.font_size || style.font_scale * 8)
    end

    def self.width(text : String, style : Style) : Float64
      if font = font_for(style)
        font.measure_width(text, pixel_size(style), style.letter_spacing)
      else
        BitmapFont.width(text, style.font_scale, style.letter_spacing)
      end
    end

    def self.height(text : String, style : Style) : Float64
      lines = BitmapFont.lines(text).size
      if max = style.max_lines
        lines = Math.min(lines, max)
      end
      lines = 1 if lines < 1

      if font = font_for(style)
        lines.to_f64 * font.line_height(pixel_size(style))
      else
        (lines.to_f64 * BitmapFont::GLYPH_HEIGHT + (lines - 1).to_f64) * style.font_scale
      end
    end

    # Wrap (when enabled) and clamp text for rendering inside `max_width`.
    # `max_lines` truncates after wrapping, adding `"..."` when `ellipsis` is on.
    def self.layout_text(text : String, style : Style, max_width : Float64) : String
      wrapped = style.text_wrap? && max_width > 0.0 ? wrap(text, style, max_width) : text
      truncate_lines(wrapped, style, max_width)
    end

    # Clamp to `style.max_lines`, optionally adding an ellipsis to the last
    # visible line. Text shorter than the limit is returned unchanged.
    def self.truncate_lines(text : String, style : Style, max_width : Float64) : String
      max = style.max_lines
      return text unless max

      lines = BitmapFont.lines(text)
      return text if lines.size <= max

      visible = lines.first(max)
      if style.ellipsis? && !visible.empty?
        suffix = "..."
        limit = max_width > 0.0 ? max_width + WRAP_TOLERANCE : width(visible.last, style) + 1.0
        last = visible.last
        if width(last + suffix, style) <= limit
          visible[visible.size - 1] = last + suffix
        else
          trimmed = ""
          last.each_char do |char|
            break if width(trimmed + char + suffix, style) > limit
            trimmed += char
          end
          visible[visible.size - 1] = trimmed + suffix
        end
      end
      visible.join('\n')
    end

    # Slack for Yoga's pixel-grid rounding, so text measured into a frame of
    # width W re-wraps identically when painted into that frame.
    WRAP_TOLERANCE = 0.75

    # Greedy word wrap to `max_width` logical pixels. Existing newlines are kept
    # and words wider than a line are broken between characters.
    def self.wrap(text : String, style : Style, max_width : Float64) : String
      return text if max_width <= 0.0 || text.empty?

      limit = max_width + WRAP_TOLERANCE
      String.build do |io|
        text.split('\n').each_with_index do |paragraph, paragraph_index|
          io << '\n' if paragraph_index > 0
          line = ""
          paragraph.split(' ').each do |word|
            candidate = line.empty? ? word : "#{line} #{word}"
            if line.empty? || width(candidate, style) <= limit
              line = candidate
            else
              io << line << '\n'
              line = word
            end

            while line.size > 1 && width(line, style) > limit
              cut = (1...line.size).reverse_each.find { |count| width(line[0, count], style) <= limit } || 1
              io << line[0, cut] << '\n'
              line = line[cut..]
            end
          end
          io << line
        end
      end
    end

    def self.line_height(style : Style) : Float64
      if font = font_for(style)
        font.line_height(pixel_size(style))
      else
        (BitmapFont::GLYPH_HEIGHT * style.font_scale).to_f64
      end
    end

    def self.ascent(style : Style) : Float64
      if font = font_for(style)
        font.ascent(pixel_size(style))
      else
        (BitmapFont::GLYPH_HEIGHT * style.font_scale).to_f64
      end
    end
  end
end
