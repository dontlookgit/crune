require "../node"
require "../bitmap_font"
require "../text_metrics"

module Crune
  # A single-line text input with a frame-time blink cursor.
  #
  # Character input is queued as `TypeText` by the platform layer or by
  # `App#type_text`. Editing keys are handled through the ordinary `KeyPress`
  # queue. Clipboard shortcuts are handled by `App`.
  class TextInput < Node
    getter placeholder : String
    getter value : String
    getter cursor_index : Int32

    @render_time : Time::Span

    def initialize(
      id : String,
      placeholder : String = "",
      *,
      value : String = "",
      font_family : String = "default",
      font_size : Int32? = nil,
      font_scale : Int32 = 2,
      padding : Float64 = 10.0,
      margin : Float64 = 0.0,
      flex_grow : Float64 = 0.0,
      width : Float64? = nil,
      height : Float64? = nil,
      background : Color | String | Nil = nil,
      foreground : Color | String | Nil = nil,
      border : Color | String | Nil = nil,
      border_width : Float64 = 1.0,
      placeholder_color : Color | String | Nil = nil,
    )
      style = Style.new(
        direction: :row,
        padding: padding,
        margin: margin,
        flex_grow: flex_grow,
        width: width,
        height: height,
        background: background,
        foreground: foreground,
        border: border,
        border_width: border_width,
        font_family: font_family,
        font_size: font_size,
        font_scale: font_scale,
      )
      super(id, "text_input", placeholder, style)
      @placeholder = placeholder
      @value = sanitize(value)
      @cursor_index = char_count(@value)
      @placeholder_color = Color.parse(placeholder_color) || style.foreground.with_alpha(128)
      @render_time = Time::Span.zero
      self.on_key do |event|
        handle_edit_key(event)
      end
    end

    def input_value : String?
      @value
    end

    def text_for_render : String
      @value.empty? ? @placeholder : @value
    end

    def text_color_for_render : Color
      @value.empty? ? @placeholder_color : style.foreground
    end

    def value=(text : String) : String
      @value = sanitize(text)
      @cursor_index = Math.min(@cursor_index, char_count(@value))
      @value
    end

    getter placeholder_color : Color

    def placeholder_color=(color : Color | String) : Color
      @placeholder_color = Color.parse(color) || @placeholder_color
    end

    def theme_changed(old_theme : Theme, new_theme : Theme) : Nil
      super
      @placeholder_color = new_theme.text_muted if @placeholder_color == old_theme.text_muted
    end

    def insert_text(text : String) : Nil
      cleaned = sanitize(text)
      return if cleaned.empty?

      chars = @value.chars
      index = @cursor_index.clamp(0, chars.size)
      @value = chars[0, index].join + cleaned + chars[index..].join
      @cursor_index = index + char_count(cleaned)
      @value
    end

    def move_cursor_left : Nil
      @cursor_index = Math.max(0, @cursor_index - 1)
    end

    def move_cursor_right : Nil
      @cursor_index = Math.min(char_count(@value), @cursor_index + 1)
    end

    def backspace : Nil
      return if @cursor_index <= 0

      chars = @value.chars
      index = @cursor_index.clamp(0, chars.size)
      chars.delete_at(index - 1)
      @value = chars.join
      @cursor_index = index - 1
    end

    def delete_forward : Nil
      chars = @value.chars
      return if @cursor_index >= chars.size

      chars.delete_at(@cursor_index)
      @value = chars.join
    end

    def advance_time(time : Time::Span) : Nil
      @render_time = time
    end

    def cursor_visible? : Bool
      return false unless state.focused

      (@render_time.total_milliseconds / 500.0).floor.to_i.even?
    end

    # Caret position in render-target pixels. The caller supplies the same DPI
    # scale used for glyph rasterization.
    def caret_rect(scale : Float64 = 1.0) : Rect?
      return nil unless cursor_visible?

      font = TextMetrics.font_for(style)
      if font
        physical_size = Math.max(1, (TextMetrics.pixel_size(style) * scale).round.to_i)
        prefix = @value.chars[0, @cursor_index.clamp(0, char_count(@value))].join
        prefix_width = font.measure_width(prefix, physical_size)
        x = frame.x * scale + style.padding * scale + prefix_width
        y = frame.y * scale + style.padding * scale
        height = font.line_height(physical_size)
        width = Math.max(1.0, scale * 1.5)
        Rect.new(x.round.to_f64, y.round.to_f64, width, height)
      else
        prefix = @value.chars[0, @cursor_index.clamp(0, char_count(@value))].join
        prefix_width = BitmapFont.width(prefix, style.font_scale) * scale
        x = (frame.x + style.padding) * scale + prefix_width
        y = (frame.y + style.padding) * scale
        height = BitmapFont.height("Ag", style.font_scale) * scale
        width = Math.max(1.0, scale * 1.5)
        Rect.new(x.round.to_f64, y.round.to_f64, width, height)
      end
    end

    private def handle_edit_key(event : KeyPress) : Nil
      case event.key.downcase
      when "backspace" then backspace
      when "delete"    then delete_forward
      when "left"      then move_cursor_left
      when "right"     then move_cursor_right
      when "home"      then @cursor_index = 0
      when "end"       then @cursor_index = char_count(@value)
      end
    end

    private def sanitize(text : String) : String
      text.each_char.reject { |char| char == '\n' || char == '\r' }.join
    end

    private def char_count(text : String) : Int32
      count = 0
      text.each_char { count += 1 }
      count
    end
  end
end
