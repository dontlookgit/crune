require "../node"

module Crune
  # A container that clips its children to its own viewport and translates them
  # by independently clamped horizontal/vertical scroll offsets.
  #
  # Give the ScrollView an explicit height (or flex-grow in a bounded parent)
  # when scrolling is intended. Without a bounded viewport it naturally grows to
  # its content and cannot scroll.
  #
  # `stick_bottom: true` keeps a log-like view pinned to the newest content when
  # the user was already at the bottom. `edge_fade:` paints a soft gradient at
  # the scrolled edges.
  class ScrollView < Node
    FADE_BANDS = 8

    getter initial_scroll_x : Float64
    getter initial_scroll_y : Float64
    property stick_bottom : Bool
    getter edge_fade : Float64
    getter edge_fade_color : Color

    @last_max_scroll_y : Float64

    # Every `Style` option is accepted as a named argument.
    def initialize(
      id : String,
      *,
      label : String = "",
      scroll_x : Float64 = 0.0,
      scroll_y : Float64 = 0.0,
      stick_bottom : Bool = false,
      edge_fade : Float64 = 0.0,
      edge_fade_color : Color | String | Nil = nil,
      **style_options,
    )
      style = Style.new(**style_options)
      super(id, "scroll_view", label, style)
      @initial_scroll_x = scroll_x
      @initial_scroll_y = scroll_y
      @scroll_offset_x = scroll_x
      @scroll_offset_y = scroll_y
      @stick_bottom = stick_bottom
      @edge_fade = Math.max(0.0, edge_fade)
      @edge_fade_color = Color.parse(edge_fade_color) || style.background || Color.from_hex("#0B0F17")
      @last_max_scroll_y = 0.0
    end

    def scrollable? : Bool
      true
    end

    # Keep the user's scroll position across reactive rebuilds unless the view
    # asks for a different initial offset.
    def adopt_retained_state(previous : Node) : Nil
      super
      return unless previous.is_a?(ScrollView)
      return unless previous.initial_scroll_x == @initial_scroll_x && previous.initial_scroll_y == @initial_scroll_y

      @scroll_offset_x = previous.scroll_offset_x
      @scroll_offset_y = previous.scroll_offset_y
      @last_max_scroll_y = previous.last_max_scroll_y
    end

    protected def last_max_scroll_y : Float64
      @last_max_scroll_y
    end

    # Largest useful horizontal offset, or zero before the first layout pass.
    def max_scroll_x : Float64
      Math.max(0.0, (@content_width || frame.width) - frame.width)
    end

    # Largest useful vertical offset, or zero before the first layout pass.
    def max_scroll_y : Float64
      Math.max(0.0, (@content_height || frame.height) - frame.height)
    end

    # Positive `dy` reveals content lower in the scroll view. The offset is
    # clamped during the next layout pass once content extents are known.
    def scroll_by(dx : Float64, dy : Float64) : Nil
      @scroll_offset_x = (@scroll_offset_x || 0.0) + dx
      @scroll_offset_y = (@scroll_offset_y || 0.0) + dy
    end

    def scroll_to(x : Float64, y : Float64) : Nil
      @scroll_offset_x = x
      @scroll_offset_y = y
    end

    def scroll_to_bottom : Nil
      @scroll_offset_x = @scroll_offset_x || 0.0
      @scroll_offset_y = max_scroll_y
    end

    # Runs after layout while child frames are still at their unscrolled
    # positions. Computes content extents, clamps offsets, then translates the
    # subtree. App calls this once per ScrollView before computing clip rects.
    def post_layout : Nil
      if children.empty?
        @content_width = frame.width
        @content_height = frame.height
        @scroll_offset_x = 0.0
        @scroll_offset_y = 0.0
        @last_max_scroll_y = 0.0
        return
      end

      # Content extents include the trailing border/padding and each child's
      # trailing margin, so the last child can scroll fully into view.
      inset = style.content_inset
      max_right = children.max_of { |child| child.frame.right + child.style.margin }
      max_bottom = children.max_of { |child| child.frame.bottom + child.style.margin }

      content_width = Math.max(0.0, max_right - frame.x + inset)
      content_height = Math.max(0.0, max_bottom - frame.y + inset)
      @content_width = content_width
      @content_height = content_height

      max_x = max_scroll_x
      max_y = max_scroll_y
      offset_x = (@scroll_offset_x || 0.0).clamp(0.0, max_x)
      offset_y = (@scroll_offset_y || 0.0).clamp(0.0, max_y)

      was_at_bottom = (@scroll_offset_y || 0.0) >= @last_max_scroll_y - 1.0
      if @stick_bottom && (@last_max_scroll_y == 0.0 || was_at_bottom)
        offset_y = max_y
      end
      @last_max_scroll_y = max_y

      @scroll_offset_x = offset_x
      @scroll_offset_y = offset_y

      return if offset_x == 0.0 && offset_y == 0.0

      children.each { |child| child.translate(-offset_x, -offset_y) }
    end

    # Soft edge fades painted after the scrolled content.
    def has_overlays? : Bool
      @edge_fade > 0.0 && max_scroll_y > 0.0
    end

    def overlays(frame : Rect, scale : Float64, clip : Rect?) : Array(Quad)
      return [] of Quad if @edge_fade <= 0.0
      return [] of Quad if max_scroll_y <= 0.0

      fade_clip = clip ? clip.intersect(frame) : frame
      return [] of Quad if fade_clip.empty?

      offset = @scroll_offset_y || 0.0
      band_height = (@edge_fade / FADE_BANDS) * scale
      return [] of Quad if band_height <= 0.0

      quads = [] of Quad
      if offset > 0.0
        FADE_BANDS.times do |band|
          alpha = (255 * (1.0 - (band + 0.5) / FADE_BANDS) * 0.9).round.to_i
          next if alpha <= 0
          y = frame.y + band * band_height
          quads << Quad.new(
            Rect.new(frame.x, y, frame.width, band_height + 0.5),
            @edge_fade_color.with_alpha(alpha),
            fade_clip,
          )
        end
      end

      if offset < max_scroll_y
        FADE_BANDS.times do |band|
          alpha = (255 * (1.0 - (band + 0.5) / FADE_BANDS) * 0.9).round.to_i
          next if alpha <= 0
          y = frame.bottom - (band + 1) * band_height
          quads << Quad.new(
            Rect.new(frame.x, y, frame.width, band_height + 0.5),
            @edge_fade_color.with_alpha(alpha),
            fade_clip,
          )
        end
      end

      quads
    end
  end
end
