require "./fonts"
require "./bitmap_font"
require "./node"

module Crune
  # Font-aware text measurement with exact BitmapFont fallback behavior.
  module TextMetrics
    def self.font_for(style : Style) : Font?
      Fonts.resolve(style.font_family)
    end

    def self.pixel_size(style : Style) : Int32
      Math.max(1, style.font_size || style.font_scale * 8)
    end

    def self.width(text : String, style : Style) : Float64
      if font = font_for(style)
        font.measure_width(text, pixel_size(style))
      else
        BitmapFont.width(text, style.font_scale)
      end
    end

    def self.height(text : String, style : Style) : Float64
      if font = font_for(style)
        font.measure_height(text, pixel_size(style))
      else
        BitmapFont.height(text, style.font_scale)
      end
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
