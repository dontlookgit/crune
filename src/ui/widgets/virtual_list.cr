require "../node"
require "../layout"
require "../layout/yoga_layout"

module Crune
  # A scrollable list that only materializes the rows near the viewport.
  #
  # The builder must produce a node with an id that is stable for the item index
  # (for example `"row-#{index}"`). Rows are laid out at `row_height` and
  # recycled while they stay near the viewport.
  #
  # ```
  # list = Crune::VirtualList.new(
  #   "servers",
  #   1_000,
  #   row_height: 44.0,
  #   builder: ->(index : Int32) { Crune::Text.new("row-#{index}", servers[index]) },
  # )
  # ```
  class VirtualList < Node
    FADE_BANDS = 8

    getter item_count : Int32
    getter row_height : Float64
    getter overscan : Int32
    getter row_builder : Proc(Int32, Node)
    getter layout_engine : LayoutEngine
    property stick_bottom : Bool
    getter edge_fade : Float64
    getter edge_fade_color : Color

    @cache : Hash(Int32, Node)
    @last_max_scroll_y : Float64

    def initialize(
      id : String,
      @item_count : Int32,
      *,
      row_height : Float64,
      builder : Proc(Int32, T),
      label : String = "",
      overscan : Int32 = 2,
      stick_bottom : Bool = false,
      edge_fade : Float64 = 0.0,
      edge_fade_color : Color | String | Nil = nil,
      layout_engine : LayoutEngine = YogaLayoutEngine.new,
      **style_options,
    ) forall T
      style = Style.new(**style_options)
      super(id, "virtual_list", label, style)
      @item_count = Math.max(0, item_count)
      @row_height = Math.max(1.0, row_height)
      @overscan = Math.max(0, overscan)
      @row_builder = ->(index : Int32) { builder.call(index).as(Node) }
      @layout_engine = layout_engine
      @stick_bottom = stick_bottom
      @edge_fade = Math.max(0.0, edge_fade)
      @edge_fade_color = Color.parse(edge_fade_color) || style.background || Color.from_hex("#0B0F17")
      @cache = Hash(Int32, Node).new
      @scroll_offset_x = 0.0
      @scroll_offset_y = 0.0
      @last_max_scroll_y = 0.0
    end

    def item_count=(value : Int32) : Int32
      @item_count = Math.max(0, value)
      @item_count
    end

    def scrollable? : Bool
      true
    end

    def max_scroll_y : Float64
      Math.max(0.0, (@content_height || frame.height) - frame.height)
    end

    def scroll_by(dx : Float64, dy : Float64) : Nil
      # Horizontal scrolling is not used by the row model.
      @scroll_offset_y = (@scroll_offset_y || 0.0) + dy
    end

    def scroll_to(x : Float64, y : Float64) : Nil
      @scroll_offset_y = y
    end

    def scroll_to_bottom : Nil
      @scroll_offset_y = max_scroll_y
    end

    def scroll_to_index(index : Int32) : Nil
      @scroll_offset_y = index.clamp(0, @item_count) * @row_height
    end

    # Drop cached rows so the next layout rebuilds them from current data. Call
    # this after mutating item data in place.
    def refresh : Nil
      prune_all
    end

    def adopt_retained_state(previous : Node) : Nil
      super
      return unless previous.is_a?(VirtualList)
      @scroll_offset_y = previous.scroll_offset_y
      @last_max_scroll_y = previous.last_max_scroll_y
    end

    protected def last_max_scroll_y : Float64
      @last_max_scroll_y
    end

    def post_layout : Nil
      inset = style.content_inset
      viewport_height = Math.max(0.0, frame.height - inset * 2.0)
      row_width = Math.max(0.0, frame.width - inset * 2.0)
      content_height = @item_count * @row_height + inset * 2.0
      @content_width = frame.width
      @content_height = content_height
      @scroll_offset_x = 0.0

      max_y = Math.max(0.0, content_height - frame.height)
      offset = (@scroll_offset_y || 0.0).clamp(0.0, max_y)
      was_at_bottom = (@scroll_offset_y || 0.0) >= @last_max_scroll_y - 1.0
      if @stick_bottom && (@last_max_scroll_y == 0.0 || was_at_bottom)
        offset = max_y
      end
      @last_max_scroll_y = max_y
      @scroll_offset_y = offset

      return prune_all if @item_count == 0 || viewport_height <= 0.0

      first = Math.max(0, (offset / @row_height).floor.to_i - @overscan)
      last = Math.min(@item_count - 1, ((offset + viewport_height) / @row_height).ceil.to_i + @overscan)
      return prune_all if last < first

      # Evict rows that are far outside the viewport.
      low_water = first - @overscan * 2
      high_water = last + @overscan * 2
      @cache.keys.each do |index|
        next if low_water <= index <= high_water
        row = @cache.delete(index)
        remove(row) if row && row.parent.try(&.same?(self))
      end

      # Keep only the current window attached. Cached rows outside it stay
      # detached until they scroll back into range.
      @cache.each do |index, row|
        next if first <= index <= last
        remove(row) if row.parent.try(&.same?(self))
      end

      (first..last).each do |index|
        row = @cache[index]?
        newly_built = row.nil?
        if row.nil?
          row = @row_builder.call(index)
          @cache[index] = row
        end

        was_child = row.parent.try(&.same?(self)) || false
        add(row) unless was_child

        # Rows added by the DSL builder are attached before this hook runs, so
        # track whether this node was just created instead of relying only on
        # the parent check.
        row.style.width = row_width
        row.style.height = @row_height
        size_changed = (row.frame.width - row_width).abs > 0.01 ||
                       (row.frame.height - @row_height).abs > 0.01
        if newly_built || !was_child || size_changed
          @layout_engine.layout(row, Size.new(row_width, @row_height))
        end

        dx = frame.x + inset + 0.0 - row.frame.x
        dy = frame.y + inset + index * @row_height - offset - row.frame.y
        row.translate(dx, dy) unless dx == 0.0 && dy == 0.0
      end
    end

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

    private def prune_all : Nil
      @cache.each_value do |row|
        remove(row) if row.parent.try(&.same?(self))
      end
      @cache.clear
    end
  end
end
