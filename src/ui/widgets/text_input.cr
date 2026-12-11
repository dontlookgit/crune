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
    # Minimum intrinsic content width, as a run of wide glyphs.
    SIZING_SAMPLE = "MMMMMMMMMM"

    getter placeholder : String
    getter value : String
    getter cursor_index : Int32
    # The `value:` this node was constructed with. Reactive rebuilds keep the
    # user's edits unless the view passes a different initial value.
    getter initial_value : String

    @render_time : Time::Span
    @on_change : Proc(String, Nil)?
    @on_submit : Proc(String, Nil)?

    # Every `Style` option is accepted as a named argument; inputs default to
    # 10px padding and a 1px border.
    def initialize(
      id : String,
      placeholder : String = "",
      *,
      value : String = "",
      placeholder_color : Color | String | Nil = nil,
      **style_options,
    )
      defaults = {direction: FlexDirection::Row, padding: 10.0, border_width: 1.0}
      style = Style.new(**defaults.merge(style_options))
      super(id, "text_input", placeholder, style)
      @placeholder = placeholder
      @value = sanitize(value)
      @initial_value = @value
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

    # Intrinsic size ignores the typed value, so an input without an explicit
    # width or flex_grow keeps a stable frame while the user types. Long values
    # are clipped to the input's frame.
    def measure_text : String
      if TextMetrics.width(@placeholder, style) > TextMetrics.width(SIZING_SAMPLE, style)
        @placeholder
      else
        SIZING_SAMPLE
      end
    end

    def text_color_for_render : Color
      @value.empty? ? @placeholder_color : style.foreground
    end

    # Set the value programmatically. Does not fire `on_change`.
    def value=(text : String) : String
      @value = sanitize(text)
      @cursor_index = Math.min(@cursor_index, char_count(@value))
      @value
    end

    def cursor_index=(index : Int32) : Int32
      @cursor_index = index.clamp(0, char_count(@value))
    end

    # Called with the new value after every user edit (typing, deleting,
    # pasting, or `App#fill`).
    def on_change(&handler : String -> _) : Nil
      @on_change = ->(value : String) { handler.call(value); nil }
    end

    # Called with the current value when Enter is pressed while focused.
    def on_submit(&handler : String -> _) : Nil
      @on_submit = ->(value : String) { handler.call(value); nil }
    end

    def replace_text(text : String) : Nil
      @value = sanitize(text)
      @cursor_index = char_count(@value)
      changed
    end

    def adopt_retained_state(previous : Node) : Nil
      super
      return unless previous.is_a?(TextInput)

      @render_time = previous.render_time
      # Keep the edit and caret when the view did not change its value, or
      # when it echoed back exactly what the user typed (a controlled input).
      if previous.initial_value == @initial_value || previous.value == @value
        @value = previous.value
        @cursor_index = previous.cursor_index.clamp(0, char_count(@value))
      end
    end

    protected def render_time : Time::Span
      @render_time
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
      changed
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
      changed
    end

    def delete_forward : Nil
      chars = @value.chars
      return if @cursor_index >= chars.size

      chars.delete_at(@cursor_index)
      @value = chars.join
      changed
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
        x = frame.x * scale + style.content_inset * scale + prefix_width
        y = frame.y * scale + style.content_inset * scale
        height = font.line_height(physical_size)
        width = Math.max(1.0, scale * 1.5)
        Rect.new(x.round.to_f64, y.round.to_f64, width, height)
      else
        prefix = @value.chars[0, @cursor_index.clamp(0, char_count(@value))].join
        prefix_width = BitmapFont.width(prefix, style.font_scale) * scale
        x = (frame.x + style.content_inset) * scale + prefix_width
        y = (frame.y + style.content_inset) * scale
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
      when "enter", "return"
        @on_submit.try &.call(@value)
      end
    end

    private def changed : Nil
      @on_change.try &.call(@value)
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
