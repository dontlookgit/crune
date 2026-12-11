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
