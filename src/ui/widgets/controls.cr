require "../node"
require "../text_metrics"

module Crune
  # A labelled boolean toggle. Clicking it, or pressing Enter/Space while it
  # is focused, flips `checked?` and fires `on_change`. The accessibility tree
  # reports `"role": "checkbox"` and `"checked": true|false`.
  class Checkbox < Node
    INDICATOR_GAP = 8.0

    getter? checked : Bool
    # The `checked:` this node was constructed with. Reactive rebuilds keep the
    # user's toggles unless the view passes a different initial value.
    getter initial_checked : Bool
    property accent : Color

    @on_change : Proc(Bool, Nil)?

    def initialize(
      id : String,
      label : String = "",
      *,
      checked : Bool = false,
      accent : Color | String | Nil = nil,
      role : String = "checkbox",
      **style_options,
    )
      defaults = {direction: FlexDirection::Row, padding: 4.0}
      super(id, role, label, Style.new(**defaults.merge(style_options)))
      @checked = checked
      @initial_checked = checked
      @accent = Color.parse(accent) || Color.from_hex("#2563EB")
    end

    # Set the state programmatically. Does not fire `on_change`.
    def checked=(value : Bool) : Bool
      @checked = value
    end

    def toggle : Nil
      @checked = !@checked
      @on_change.try &.call(@checked)
    end

    def on_change(&handler : Bool -> _) : Nil
      @on_change = ->(value : Bool) { handler.call(value); nil }
    end

    def perform_click : Nil
      toggle
      super
    end

    def interactive? : Bool
      !effectively_disabled?
    end

    def focusable? : Bool
      !effectively_disabled?
    end

    def draws_label? : Bool
      true
    end

    def checked_value : Bool?
      @checked
    end

    def adopt_retained_state(previous : Node) : Nil
      super
      if previous.is_a?(Checkbox) && previous.initial_checked == @initial_checked
        @checked = previous.checked?
      end
    end

    # Side of the square indicator, matched to the label's line height.
    def indicator_size : Float64
      Math.max(12.0, TextMetrics.line_height(style).round)
    end

    def indicator_width : Float64
      indicator_size
    end

    def label_offset_x : Float64
      indicator_width + (label.empty? ? 0.0 : INDICATOR_GAP)
    end

    def min_content_height : Float64
      indicator_size
    end

    def has_decorations? : Bool
      true
    end

    def decorations(frame : Rect, scale : Float64) : Array(Quad)
      size = indicator_size * scale
      inset = style.content_inset * scale
      content_height = frame.height - inset * 2.0
      box = Rect.new(frame.x + inset, frame.y + inset + Math.max(0.0, content_height - size) / 2.0, size, size)
      radius = size * 0.25

      if @checked
        mark = box.inset(size * 0.3)
        [
          Quad.new(box, @accent, nil, radius),
          Quad.new(mark, Color::WHITE, nil, mark.width * 0.25),
        ]
      else
        outline = style.border_color || style.foreground.with_alpha(140)
        [Quad.new(box, outline, nil, radius, Math.max(1.0, 1.5 * scale))]
      end
    end
  end

  # A checkbox drawn as a sliding track and knob (`"role": "switch"`).
  class Switch < Checkbox
    def initialize(id : String, label : String = "", *, checked : Bool = false, accent : Color | String | Nil = nil, **style_options)
      super(id, label, **style_options.merge({checked: checked, accent: accent, role: "switch"}))
    end

    def indicator_width : Float64
      (indicator_size * 1.8).round
    end

    def decorations(frame : Rect, scale : Float64) : Array(Quad)
      height = indicator_size * scale
      width = indicator_width * scale
      inset = style.content_inset * scale
      content_height = frame.height - inset * 2.0
      track = Rect.new(frame.x + inset, frame.y + inset + Math.max(0.0, content_height - height) / 2.0, width, height)
      knob_size = height - 4.0 * scale
      knob_x = checked? ? track.right - 2.0 * scale - knob_size : track.x + 2.0 * scale
      knob = Rect.new(knob_x, track.y + 2.0 * scale, knob_size, knob_size)
      track_color = checked? ? accent : (style.border_color || style.foreground.with_alpha(90))

      [
        Quad.new(track, track_color, nil, height / 2.0),
        Quad.new(knob, Color::WHITE, nil, knob_size / 2.0),
      ]
    end
  end

  # A determinate progress indicator. `value` is clamped to 0..1 and reported
  # as `"progress"` in the accessibility tree; `label` is its accessible name.
  class ProgressBar < Node
    getter value : Float64
    property accent : Color

    def initialize(id : String, value : Float64 = 0.0, *, label : String = "", accent : Color | String | Nil = nil, **style_options)
      defaults = {height: 8.0, radius: 4.0, background: "#1E293B"}
      super(id, "progressbar", label, Style.new(**defaults.merge(style_options)))
      @value = value.clamp(0.0, 1.0)
      @accent = Color.parse(accent) || Color.from_hex("#2563EB")
    end

    def value=(value : Float64) : Float64
      @value = value.clamp(0.0, 1.0)
    end

    def progress_value : Float64?
      @value
    end

    def has_decorations? : Bool
      @value > 0.0
    end

    def decorations(frame : Rect, scale : Float64) : Array(Quad)
      return [] of Quad if @value <= 0.0

      fill = Rect.new(frame.x, frame.y, frame.width * @value, frame.height)
      [Quad.new(fill, @accent, nil, Math.min(style.radius * scale, fill.width / 2.0))]
    end
  end
end
