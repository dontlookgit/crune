require "../node"
require "../bitmap_font"
require "../text_metrics"

module Crune
  # A text input with a frame-time blink caret, selection, undo, and optional
  # multiline/secure behavior.
  #
  # Character input is queued as `TypeText` by the platform layer or by
  # `App#type_text`. Editing keys are handled through the ordinary `KeyPress`
  # queue. Clipboard shortcuts are handled by `App`, which uses
  # `selected_text` when a range is selected.
  #
  # Secure inputs render a bullet per character but keep the real value for
  # `input_value`, copy, and submission. Multiline inputs accept newlines and
  # move the caret across lines with Up/Down/Home/End.
  class TextInput < Node
    # Minimum intrinsic content width, as a run of wide glyphs.
    SIZING_SAMPLE = "MMMMMMMMMM"
    MAX_UNDO      = 100
    MASK_CHAR     = '•'

    private record UndoState, value : String, cursor_index : Int32

    getter placeholder : String
    getter value : String
    getter cursor_index : Int32
    # The `value:` this node was constructed with. Reactive rebuilds keep the
    # user's edits unless the view passes a different initial value.
    getter initial_value : String
    getter? multiline : Bool
    getter? secure : Bool
    getter selection_anchor : Int32?
    getter preedit : String
    getter min_lines : Int32

    @render_time : Time::Span
    @on_change : Proc(String, Nil)?
    @on_submit : Proc(String, Nil)?
    @selection_color : Color
    @undo_stack : Array(UndoState)
    @redo_stack : Array(UndoState)

    # Every `Style` option is accepted as a named argument; inputs default to
    # 10px padding and a 1px border.
    def initialize(
      id : String,
      placeholder : String = "",
      *,
      value : String = "",
      placeholder_color : Color | String | Nil = nil,
      multiline : Bool = false,
      secure : Bool = false,
      password : Bool = false,
      min_lines : Int32 = 1,
      selection_color : Color | String | Nil = nil,
      **style_options,
    )
      defaults = {direction: FlexDirection::Row, padding: 10.0, border_width: 1.0}
      style = Style.new(**defaults.merge(style_options))
      super(id, "text_input", placeholder, style)
      @placeholder = placeholder
      @multiline = multiline
      @secure = secure || password
      @min_lines = Math.max(1, min_lines)
      @value = sanitize(value)
      @initial_value = @value
      @cursor_index = char_count(@value)
      @selection_anchor = nil
      @placeholder_color = Color.parse(placeholder_color) || style.foreground.with_alpha(128)
      @selection_color = Color.parse(selection_color) || Color.from_hex("#2563EB").with_alpha(90)
      @render_time = Time::Span.zero
      @preedit = ""
      @undo_stack = [] of UndoState
      @redo_stack = [] of UndoState
      self.on_key do |event|
        handle_edit_key(event)
      end
    end

    def input_value : String?
      @value
    end

    # Secure inputs redact their value in public tree snapshots.
    def snapshot_value : String?
      @secure ? masked(@value) : @value
    end

    # Copying a secure input requires an explicit selection.
    def copyable_text : String?
      @secure ? selected_text : @value
    end

    def text_for_render : String
      return @placeholder if @value.empty?
      @secure ? masked(@value) : @value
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

    def min_content_height : Float64
      return super unless @multiline
      physical_line_height(1.0, TextMetrics.pixel_size(style)) * @min_lines
    end

    # Set the value programmatically. Does not fire `on_change`.
    def value=(text : String) : String
      @value = sanitize(text)
      @cursor_index = Math.min(@cursor_index, char_count(@value))
      @selection_anchor = nil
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

    # Called with the current value when Enter is pressed while focused. In a
    # multiline input, Ctrl/Cmd+Enter submits and plain Enter inserts a newline.
    def on_submit(&handler : String -> _) : Nil
      @on_submit = ->(value : String) { handler.call(value); nil }
    end

    def replace_text(text : String) : Nil
      push_undo
      @value = sanitize(text)
      @cursor_index = char_count(@value)
      @selection_anchor = nil
      changed
    end

    def adopt_retained_state(previous : Node) : Nil
      super
      return unless previous.is_a?(TextInput)

      @render_time = previous.render_time
      @preedit = previous.preedit
      # Keep the edit and caret when the view did not change its value, or
      # when it echoed back exactly what the user typed (a controlled input).
      if previous.initial_value == @initial_value || previous.value == @value
        @value = previous.value
        @cursor_index = previous.cursor_index.clamp(0, char_count(@value))
        @selection_anchor = previous.selection_anchor.try { |anchor| anchor.clamp(0, char_count(@value)) }
      end
    end

    protected def render_time : Time::Span
      @render_time
    end

    getter placeholder_color : Color

    def placeholder_color=(color : Color | String) : Color
      @placeholder_color = Color.parse(color) || @placeholder_color
    end

    def selection_color=(color : Color | String) : Color
      @selection_color = Color.parse(color) || @selection_color
    end

    def theme_changed(old_theme : Theme, new_theme : Theme) : Nil
      super
      @placeholder_color = new_theme.text_muted if @placeholder_color == old_theme.text_muted
    end

    # --- Selection -------------------------------------------------------

    def selection_range : {Int32, Int32}?
      anchor = @selection_anchor
      return nil unless anchor
      return nil if anchor == @cursor_index

      {Math.min(anchor, @cursor_index), Math.max(anchor, @cursor_index)}
    end

    def selection? : Bool
      !selection_range.nil?
    end

    # The selected substring, or nil when there is no range.
    def selected_text : String?
      range = selection_range
      return nil unless range
      @value.chars[range[0], range[1] - range[0]].join
    end

    def select_all : Nil
      @selection_anchor = 0
      @cursor_index = char_count(@value)
    end

    def select_range(start_index : Int32, end_index : Int32) : Nil
      size = char_count(@value)
      @selection_anchor = start_index.clamp(0, size)
      @cursor_index = end_index.clamp(0, size)
    end

    # Character index nearest a logical window point. Accounts for multiline
    # rows and `text_align`, and uses the masked text for secure inputs.
    def index_at(x : Float64, y : Float64) : Int32
      rendered = @value.empty? ? "" : (@secure ? masked(@value) : @value)
      ranges = line_ranges
      physical_size = TextMetrics.pixel_size(style)
      line_height = physical_line_height(1.0, physical_size)
      inset = style.content_inset
      content_width = Math.max(0.0, frame.width - inset * 2.0)
      local_y = y - (frame.y + inset)
      line = 0
      if @multiline && line_height > 0.0
        line = (local_y / line_height).floor.to_i.clamp(0, ranges.size - 1)
      end

      line_start, line_end = ranges[line]
      line_text = rendered_line(rendered, line)
      align_offset = alignment_offset(line_text, physical_size, 1.0, content_width)
      local_x = x - (frame.x + inset) - align_offset

      best_index = line_start
      best_distance = local_x.abs
      prefix = ""
      line_text.each_char_with_index do |char, offset|
        prefix += char.to_s
        width = measure_line(prefix, physical_size, 1.0)
        distance = (local_x - width).abs
        if distance <= best_distance
          best_distance = distance
          best_index = line_start + offset + 1
        end
      end
      best_index.clamp(line_start, line_end)
    end

    def clear_selection : Nil
      @selection_anchor = nil
    end

    # Delete the selected range, if any, as a single undoable edit.
    def delete_selection : Nil
      return unless selection_range
      push_undo
      replace_selection_with("")
      changed
    end

    # --- Editing ---------------------------------------------------------

    def insert_text(text : String) : Nil
      cleaned = sanitize(text)
      return if cleaned.empty?

      push_undo
      replace_selection_with(cleaned)
      changed
    end

    def move_cursor_left(*, extend_selection : Bool = false) : Nil
      begin_move(extend_selection)
      @cursor_index = Math.max(0, @cursor_index - 1)
      end_move(extend_selection)
    end

    def move_cursor_right(*, extend_selection : Bool = false) : Nil
      begin_move(extend_selection)
      @cursor_index = Math.min(char_count(@value), @cursor_index + 1)
      end_move(extend_selection)
    end

    def move_cursor_up(*, extend_selection : Bool = false) : Nil
      return if @cursor_index <= 0
      unless @multiline
        move_cursor_left(extend_selection: extend_selection)
        return
      end

      ranges = line_ranges
      line, column = line_and_column(@cursor_index, ranges)
      return if line == 0

      begin_move(extend_selection)
      target = ranges[line - 1]
      @cursor_index = target[0] + Math.min(column, target[1] - target[0])
      end_move(extend_selection)
    end

    def move_cursor_down(*, extend_selection : Bool = false) : Nil
      return if @cursor_index >= char_count(@value)
      unless @multiline
        move_cursor_right(extend_selection: extend_selection)
        return
      end

      ranges = line_ranges
      line, column = line_and_column(@cursor_index, ranges)
      return if line >= ranges.size - 1

      begin_move(extend_selection)
      target = ranges[line + 1]
      @cursor_index = target[0] + Math.min(column, target[1] - target[0])
      end_move(extend_selection)
    end

    def move_home(*, extend_selection : Bool = false, document : Bool = false) : Nil
      begin_move(extend_selection)
      if @multiline && !document
        ranges = line_ranges
        line, _column = line_and_column(@cursor_index, ranges)
        @cursor_index = ranges[line][0]
      else
        @cursor_index = 0
      end
      end_move(extend_selection)
    end

    def move_end(*, extend_selection : Bool = false, document : Bool = false) : Nil
      begin_move(extend_selection)
      if @multiline && !document
        ranges = line_ranges
        line, _column = line_and_column(@cursor_index, ranges)
        @cursor_index = ranges[line][1]
      else
        @cursor_index = char_count(@value)
      end
      end_move(extend_selection)
    end

    def backspace : Nil
      if selection_range
        push_undo
        replace_selection_with("")
        changed
        return
      end
      return if @cursor_index <= 0

      chars = @value.chars
      index = @cursor_index.clamp(0, chars.size)
      push_undo
      chars.delete_at(index - 1)
      @value = chars.join
      @cursor_index = index - 1
      changed
    end

    def delete_forward : Nil
      if selection_range
        push_undo
        replace_selection_with("")
        changed
        return
      end

      chars = @value.chars
      return if @cursor_index >= chars.size

      push_undo
      chars.delete_at(@cursor_index)
      @value = chars.join
      changed
    end

    # --- Undo / redo -----------------------------------------------------

    def undo : Nil
      state = @undo_stack.pop?
      return unless state

      @redo_stack << UndoState.new(@value, @cursor_index)
      @value = state.value
      @cursor_index = state.cursor_index.clamp(0, char_count(@value))
      @selection_anchor = nil
      changed
    end

    def redo : Nil
      state = @redo_stack.pop?
      return unless state

      @undo_stack << UndoState.new(@value, @cursor_index)
      @value = state.value
      @cursor_index = state.cursor_index.clamp(0, char_count(@value))
      @selection_anchor = nil
      changed
    end

    # --- IME -------------------------------------------------------------

    # Set the in-progress composition string. Platform IME backends can call
    # this while composing; commit with `commit_preedit`.
    def preedit=(text : String) : String
      @preedit = text
    end

    def commit_preedit(text : String) : Nil
      @preedit = ""
      insert_text(text)
    end

    def advance_time(time : Time::Span) : Nil
      @render_time = time
    end

    def cursor_visible? : Bool
      return false unless state.focused

      (@render_time.total_milliseconds / 500.0).floor.to_i.even?
    end

    # Selection highlight quads in render-target pixels. Drawn before the
    # label by `QuadBuilder`.
    def has_decorations? : Bool
      !selection_range.nil?
    end

    def decorations(frame : Rect, scale : Float64) : Array(Quad)
      return [] of Quad unless selection_range

      rendered = @secure ? masked(@value) : @value
      ranges = line_ranges
      physical_size = Math.max(1, (TextMetrics.pixel_size(style) * scale).round.to_i)
      line_height = physical_line_height(scale, physical_size)
      origin_x = frame.x + style.content_inset * scale
      origin_y = frame.y + style.content_inset * scale
      selected = selection_range.not_nil!
      quads = [] of Quad

      ranges.each_with_index do |(line_start, line_end), line_index|
        from = Math.max(line_start, selected[0])
        to = Math.min(line_end, selected[1])
        next if to <= from

        line_text = rendered_line(rendered, line_index)
        start_prefix = line_text.chars[0, from - line_start].join
        end_prefix = line_text.chars[0, to - line_start].join
        content_width = Math.max(0.0, frame.width - style.content_inset * scale * 2.0)
        align = alignment_offset(line_text, physical_size, scale, content_width)
        left = origin_x + align + measure_line(start_prefix, physical_size, scale)
        right = origin_x + align + measure_line(end_prefix, physical_size, scale)
        width = Math.max(1.0 * scale, right - left)
        top = origin_y + line_index * line_height
        quads << Quad.new(Rect.new(left, top, width, line_height), @selection_color)
      end

      quads
    end

    # Caret position in render-target pixels. The caller supplies the same DPI
    # scale used for glyph rasterization.
    def caret_rect(scale : Float64 = 1.0) : Rect?
      return nil unless cursor_visible?

      rendered = @value.empty? ? "" : (@secure ? masked(@value) : @value)
      ranges = line_ranges
      line, column = line_and_column(@cursor_index, ranges)
      line_text = rendered_line(rendered, line)
      prefix = line_text.chars[0, column].join
      physical_size = Math.max(1, (TextMetrics.pixel_size(style) * scale).round.to_i)
      font = TextMetrics.font_for(style)
      content_width = Math.max(0.0, frame.width * scale - style.content_inset * scale * 2.0)
      align = alignment_offset(line_text, physical_size, scale, content_width)

      if font
        prefix_width = font.measure_width(prefix, physical_size, style.letter_spacing * scale)
        x = frame.x * scale + style.content_inset * scale + align + prefix_width
        y = frame.y * scale + style.content_inset * scale + line * font.line_height(physical_size)
        height = font.line_height(physical_size)
        width = Math.max(1.0, scale * 1.5)
        Rect.new(x.round.to_f64, y.round.to_f64, width, height)
      else
        prefix_width = BitmapFont.line_width(prefix, style.font_scale, style.letter_spacing) * scale
        advance = BitmapFont.line_advance(style.font_scale) * scale
        x = (frame.x + style.content_inset) * scale + align + prefix_width
        y = (frame.y + style.content_inset) * scale + line * advance
        height = BitmapFont.height("Ag", style.font_scale) * scale
        width = Math.max(1.0, scale * 1.5)
        Rect.new(x.round.to_f64, y.round.to_f64, width, height)
      end
    end

    private def handle_edit_key(event : KeyPress) : Nil
      modifiers = event.modifiers.map(&.downcase)
      shift = modifiers.includes?("shift")
      command = modifiers.any? { |modifier| modifier.in?("control", "ctrl", "super", "command", "cmd", "meta") }

      case event.key.downcase
      when "a"
        select_all if command
      when "z"
        if command
          shift ? redo : undo
        end
      when "y"
        redo if command
      when "c", "x", "v"
        # Clipboard shortcuts are handled by App before widget dispatch.
      when "backspace" then backspace
      when "delete"    then delete_forward
      when "left"      then move_cursor_left(extend_selection: shift)
      when "right"     then move_cursor_right(extend_selection: shift)
      when "up"        then move_cursor_up(extend_selection: shift)
      when "down"      then move_cursor_down(extend_selection: shift)
      when "home"      then move_home(extend_selection: shift, document: command)
      when "end"       then move_end(extend_selection: shift, document: command)
      when "enter", "return"
        if @multiline && !command
          insert_text("\n")
        else
          @on_submit.try &.call(@value)
        end
      end
    end

    private def begin_move(extend_selection : Bool) : Nil
      @selection_anchor ||= @cursor_index if extend_selection
    end

    private def end_move(extend_selection : Bool) : Nil
      clear_selection unless extend_selection
    end

    private def replace_selection_with(text : String) : Nil
      chars = @value.chars
      if range = selection_range
        start = range[0]
        prefix = chars[0, start]
        suffix = chars[range[1], chars.size - range[1]]
      else
        start = @cursor_index.clamp(0, chars.size)
        prefix = chars[0, start]
        suffix = chars[start, chars.size - start]
      end

      inserted = text.chars
      @value = (prefix + inserted + suffix).join
      @cursor_index = start + inserted.size
      @selection_anchor = nil
    end

    private def push_undo : Nil
      @undo_stack << UndoState.new(@value, @cursor_index)
      @undo_stack.shift if @undo_stack.size > MAX_UNDO
      @redo_stack.clear
    end

    private def changed : Nil
      @on_change.try &.call(@value)
    end

    private def sanitize(text : String) : String
      if @multiline
        text.gsub("\r\n", "\n").each_char.reject { |char| char == '\r' }.join
      else
        text.each_char.reject { |char| char == '\n' || char == '\r' }.join
      end
    end

    private def masked(text : String) : String
      String.build do |io|
        text.each_char do |char|
          io << (char == '\n' ? '\n' : MASK_CHAR)
        end
      end
    end

    private def line_ranges : Array({Int32, Int32})
      ranges = [] of {Int32, Int32}
      start = 0
      @value.each_char_with_index do |char, index|
        if char == '\n'
          ranges << {start, index}
          start = index + 1
        end
      end
      ranges << {start, char_count(@value)}
      ranges
    end

    private def line_and_column(index : Int32, ranges : Array({Int32, Int32})) : {Int32, Int32}
      index = index.clamp(0, char_count(@value))
      ranges.each_with_index do |(start, finish), line|
        if index <= finish
          return {line, index - start}
        end
      end
      {ranges.size - 1, 0}
    end

    private def rendered_line(rendered : String, line : Int32) : String
      BitmapFont.lines(rendered)[line]? || ""
    end

    private def measure_line(text : String, physical_size : Int32, scale : Float64) : Float64
      if font = TextMetrics.font_for(style)
        font.measure_width(text, physical_size, style.letter_spacing * scale)
      else
        BitmapFont.line_width(text, style.font_scale, style.letter_spacing) * scale
      end
    end

    private def alignment_offset(line_text : String, physical_size : Int32, scale : Float64, content_width : Float64) : Float64
      line_width = measure_line(line_text, physical_size, scale)
      case style.text_align
      when .center?
        Math.max(0.0, (content_width - line_width) / 2.0)
      when .end?
        Math.max(0.0, content_width - line_width)
      else
        0.0
      end
    end

    private def physical_line_height(scale : Float64, physical_size : Int32) : Float64
      if font = TextMetrics.font_for(style)
        font.line_height(physical_size)
      else
        BitmapFont.line_advance(style.font_scale) * scale
      end
    end

    private def char_count(text : String) : Int32
      count = 0
      text.each_char { count += 1 }
      count
    end
  end

  # A multiline `TextInput`. Enter inserts a newline; Ctrl/Cmd+Enter submits.
  #
  # ```
  # notes = Crune::TextArea.new("notes", "Write something", min_lines: 5)
  # ```
  class TextArea < TextInput
    def initialize(
      id : String,
      placeholder : String = "",
      *,
      value : String = "",
      placeholder_color : Color | String | Nil = nil,
      min_lines : Int32 = 4,
      **style_options,
    )
      options = {
        value:             value,
        placeholder_color: placeholder_color,
        multiline:         true,
        min_lines:         min_lines,
      }.merge(style_options)
      super(id, placeholder, **options)
    end
  end
end
