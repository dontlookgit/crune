require "../bindings/lib_freetype"
require "./bitmap_font"

module Crune
  class FontError < Exception
  end

  # One horizontal run of equal-alpha pixels inside a rasterized glyph.
  # Coordinates are relative to the rounded glyph bitmap origin.
  record FontGlyphRun,
    x : Int32,
    y : Int32,
    width : Int32,
    height : Int32,
    alpha : UInt8

  private record FontGlyph,
    glyph_index : UInt32,
    advance : Float64,
    runs : Array(FontGlyphRun)

  private record FontSizeMetrics,
    ascent : Float64,
    descent : Float64,
    line_height : Float64

  # A loaded TTF/OTF face with cached FreeType metrics and rasterized glyphs.
  #
  # Font instances are not thread-safe, matching Crune's single-threaded model.
  # The FreeType library and faces are process-lifetime resources; faces remain
  # readable for as long as the Font object (and usually the Fonts registry)
  # keeps them alive.
  class Font
    @@library : LibFreeType::FT_Library?

    getter name : String
    getter path : String
    getter family : String
    getter style_name : String

    @library : LibFreeType::FT_Library
    @face : LibFreeType::FT_Face
    @current_pixel_size : Int32?
    @size_metrics : Hash(Int32, FontSizeMetrics)
    @glyphs : Hash(Tuple(Int32, UInt32), FontGlyph)
    @kerning : Hash(Tuple(Int32, UInt32, UInt32), Float64)

    def initialize(@name : String, @path : String)
      raise ArgumentError.new("font name must not be empty") if @name.empty?
      raise ArgumentError.new("font path must not be empty") if @path.empty?
      raise FontError.new("font file does not exist: #{@path}") unless File.file?(@path)

      @library = self.class.freetype_library
      face = Pointer(LibFreeType::FT_FaceRec).null
      error = LibFreeType.new_face(@library, @path.to_unsafe, LibC::Long.new(0), pointerof(face))
      raise FontError.new("FT_New_Face failed for #{@path} (FreeType error #{error})") unless error == 0
      raise FontError.new("FT_New_Face returned a null face for #{@path}") if face.null?
      @face = face

      @family = c_string(face.value.family_name, fallback: @name)
      @style_name = c_string(face.value.style_name, fallback: "Regular")
      @current_pixel_size = nil
      @size_metrics = Hash(Int32, FontSizeMetrics).new
      @glyphs = Hash(Tuple(Int32, UInt32), FontGlyph).new
      @kerning = Hash(Tuple(Int32, UInt32, UInt32), Float64).new
    end

    # Width of the widest line in pixels, including cached kerning advances and
    # optional extra tracking between characters.
    def measure_width(text : String, pixel_size : Int32, letter_spacing : Float64 = 0.0) : Float64
      size = clamp_size(pixel_size)
      max_width = 0.0

      BitmapFont.lines(text).each do |line|
        width = line_width(line, size, letter_spacing)
        max_width = width if width > max_width
      end

      max_width
    end

    # Text block height: one line height per logical line.
    def measure_height(text : String, pixel_size : Int32) : Float64
      size = clamp_size(pixel_size)
      BitmapFont.lines(text).size.to_f64 * line_height(size)
    end

    def line_height(pixel_size : Int32) : Float64
      metrics_for(clamp_size(pixel_size)).line_height
    end

    def ascent(pixel_size : Int32) : Float64
      metrics_for(clamp_size(pixel_size)).ascent
    end

    def descent(pixel_size : Int32) : Float64
      metrics_for(clamp_size(pixel_size)).descent
    end

    # Yield one pixel-aligned alpha run at a time. Advances and kerning stay
    # fractional; only each glyph bitmap origin is rounded to whole pixels.
    #
    # The block receives `x, y, width, height, alpha` where the rectangle is in
    # pixel coordinates and `alpha` is 0..255 grayscale coverage.
    def each_glyph_run(text : String, pixel_size : Int32, origin_x : Float64, baseline_y : Float64, letter_spacing : Float64 = 0.0, &) : Nil
      size = clamp_size(pixel_size)
      line_height = self.line_height(size)

      BitmapFont.lines(text).each_with_index do |line, line_index|
        pen_x = 0.0
        previous_glyph_index : UInt32? = nil
        baseline = baseline_y + line_index.to_f64 * line_height

        chars = line.chars
        chars.each_with_index do |char, char_index|
          glyph = glyph_for(char.ord.to_u32, size)
          if previous = previous_glyph_index
            pen_x += kerning_between(previous, glyph.glyph_index, size)
          end

          bitmap_origin_x = (origin_x + pen_x).round.to_i
          bitmap_origin_y = baseline.round.to_i

          glyph.runs.each do |run|
            yield(
              bitmap_origin_x + run.x,
              bitmap_origin_y + run.y,
              run.width,
              run.height,
              run.alpha,
            )
          end

          pen_x += glyph.advance
          pen_x += letter_spacing if char_index + 1 < chars.size
          previous_glyph_index = glyph.glyph_index
        end
      end
    end

    def self.freetype_library : LibFreeType::FT_Library
      if existing = @@library
        return existing
      end

      created : LibFreeType::FT_Library = Pointer(Void).null
      error = LibFreeType.init_free_type(pointerof(created))
      raise FontError.new("FT_Init_FreeType failed (FreeType error #{error})") unless error == 0
      @@library = created
      created
    end

    private def clamp_size(pixel_size : Int32) : Int32
      pixel_size < 1 ? 1 : pixel_size
    end

    private def metrics_for(size : Int32) : FontSizeMetrics
      if metrics = @size_metrics[size]?
        return metrics
      end

      ensure_pixel_size(size)
      face_size = @face.value.size
      raise FontError.new("FreeType face has no active size") if face_size.null?
      raw = face_size.value.metrics

      ascent = raw.ascender.to_f64 / 64.0
      descent = raw.descender.to_f64 / 64.0
      line_height = raw.height.to_f64 / 64.0
      line_height = ascent - descent if line_height <= 0.0
      line_height = 1.0 if line_height <= 0.0

      metrics = FontSizeMetrics.new(ascent, descent, line_height)
      @size_metrics[size] = metrics
      metrics
    end

    private def ensure_pixel_size(size : Int32) : Nil
      return if @current_pixel_size == size

      error = LibFreeType.set_pixel_sizes(@face, 0_u32, size.to_u32)
      raise FontError.new("FT_Set_Pixel_Sizes(#{size}) failed (FreeType error #{error})") unless error == 0
      @current_pixel_size = size
    end

    private def line_width(line : String, size : Int32, letter_spacing : Float64 = 0.0) : Float64
      pen_x = 0.0
      previous_glyph_index : UInt32? = nil
      chars = line.chars

      chars.each_with_index do |char, char_index|
        glyph = glyph_for(char.ord.to_u32, size)
        if previous = previous_glyph_index
          pen_x += kerning_between(previous, glyph.glyph_index, size)
        end
        pen_x += glyph.advance
        pen_x += letter_spacing if char_index + 1 < chars.size
        previous_glyph_index = glyph.glyph_index
      end

      pen_x
    end

    private def glyph_for(codepoint : UInt32, size : Int32) : FontGlyph
      key = {size, codepoint}
      if glyph = @glyphs[key]?
        return glyph
      end

      ensure_pixel_size(size)
      glyph_index = LibFreeType.get_char_index(@face, LibC::ULong.new(codepoint))
      if glyph_index == 0
        glyph_index = LibFreeType.get_char_index(@face, LibC::ULong.new('?'.ord))
      end

      flags = LibFreeType::FT_LOAD_RENDER | LibFreeType::FT_LOAD_TARGET_LIGHT
      error = LibFreeType.load_glyph(@face, glyph_index, flags)
      raise FontError.new("FT_Load_Glyph(#{glyph_index}) failed (FreeType error #{error})") unless error == 0

      slot = @face.value.glyph
      raise FontError.new("FreeType face has no glyph slot") if slot.null?
      glyph_slot = slot.value
      advance = glyph_slot.advance.x.to_f64 / 64.0
      runs = rasterize(glyph_slot.bitmap, glyph_slot.bitmap_left, glyph_slot.bitmap_top)

      glyph = FontGlyph.new(glyph_index, advance, runs)
      @glyphs[key] = glyph
      glyph
    end

    private def rasterize(bitmap : LibFreeType::FT_Bitmap, bitmap_left : Int32, bitmap_top : Int32) : Array(FontGlyphRun)
      width = bitmap.width.to_i
      rows = bitmap.rows.to_i
      return [] of FontGlyphRun if width <= 0 || rows <= 0 || bitmap.buffer.null?

      runs = [] of FontGlyphRun
      rows.times do |row|
        row_offset = bitmap.pitch >= 0 ? row * bitmap.pitch : (rows - 1 - row) * -bitmap.pitch
        column = 0

        while column < width
          alpha = alpha_at(bitmap, row_offset, column)
          if alpha == 0
            column += 1
            next
          end

          run_start = column
          while column < width && alpha_at(bitmap, row_offset, column) == alpha
            column += 1
          end

          runs << FontGlyphRun.new(
            bitmap_left + run_start,
            -bitmap_top + row,
            column - run_start,
            1,
            alpha,
          )
        end
      end

      runs
    end

    private def alpha_at(bitmap : LibFreeType::FT_Bitmap, row_offset : Int32, column : Int32) : UInt8
      case bitmap.pixel_mode
      when LibFreeType::FT_PIXEL_MODE_MONO
        byte = bitmap.buffer[row_offset + column // 8]
        (byte & (0x80_u8 >> (column % 8))) != 0 ? 255_u8 : 0_u8
      when LibFreeType::FT_PIXEL_MODE_GRAY
        bitmap.buffer[row_offset + column]
      else
        0_u8
      end
    end

    private def kerning_between(left : UInt32, right : UInt32, size : Int32) : Float64
      key = {size, left, right}
      if value = @kerning[key]?
        return value
      end

      ensure_pixel_size(size)
      vector = LibFreeType::FT_Vector.new(x: LibC::Long.new(0), y: LibC::Long.new(0))
      error = LibFreeType.get_kerning(
        @face,
        left,
        right,
        LibFreeType::FT_KERNING_UNFITTED,
        pointerof(vector),
      )
      value = error == 0 ? vector.x.to_f64 / 64.0 : 0.0
      @kerning[key] = value
      value
    end

    private def c_string(pointer : LibFreeType::FT_String*, fallback : String) : String
      pointer.null? ? fallback : String.new(pointer)
    end
  end
end
