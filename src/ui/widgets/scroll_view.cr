require "../node"

module Crune
  # A container that clips its children to its own viewport and translates them
  # by independently clamped horizontal/vertical scroll offsets.
  #
  # Give the ScrollView an explicit height (or flex-grow in a bounded parent)
  # when scrolling is intended. Without a bounded viewport it naturally grows to
  # its content and cannot scroll.
  class ScrollView < Node
    getter initial_scroll_x : Float64
    getter initial_scroll_y : Float64

    def initialize(
      id : String,
      *,
      label : String = "",
      direction : FlexDirection | Symbol | String = FlexDirection::Column,
      padding : Float64 = 0.0,
      gap : Float64 = 0.0,
      margin : Float64 = 0.0,
      flex_grow : Float64 = 0.0,
      width : Float64? = nil,
      height : Float64? = nil,
      background : Color | String | Nil = nil,
      foreground : Color | String | Nil = nil,
      border : Color | String | Nil = nil,
      border_width : Float64 = 0.0,
      font_family : String = "default",
      font_size : Int32? = nil,
      scroll_x : Float64 = 0.0,
      scroll_y : Float64 = 0.0,
    )
      style = Style.new(
        direction: direction,
        padding: padding,
        gap: gap,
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
      )
      super(id, "scroll_view", label, style)
      @initial_scroll_x = scroll_x
      @initial_scroll_y = scroll_y
      @scroll_offset_x = scroll_x
      @scroll_offset_y = scroll_y
    end

    def scrollable? : Bool
      true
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

    # Runs after layout while child frames are still at their unscrolled
    # positions. Computes content extents, clamps offsets, then translates the
    # subtree. App calls this once per ScrollView before computing clip rects.
    def post_layout : Nil
      if children.empty?
        @content_width = frame.width
        @content_height = frame.height
        @scroll_offset_x = 0.0
        @scroll_offset_y = 0.0
        return
      end

      padding = style.padding
      max_right = children.max_of(&.frame.right)
      max_bottom = children.max_of(&.frame.bottom)

      content_width = Math.max(0.0, max_right - frame.x + padding)
      content_height = Math.max(0.0, max_bottom - frame.y + padding)
      @content_width = content_width
      @content_height = content_height

      max_x = max_scroll_x
      max_y = max_scroll_y
      offset_x = (@scroll_offset_x || 0.0).clamp(0.0, max_x)
      offset_y = (@scroll_offset_y || 0.0).clamp(0.0, max_y)
      @scroll_offset_x = offset_x
      @scroll_offset_y = offset_y

      return if offset_x == 0.0 && offset_y == 0.0

      children.each { |child| child.translate(-offset_x, -offset_y) }
    end
  end
end
