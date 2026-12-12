require "../node"
require "../layout"
require "../layout/yoga_layout"

module Crune
  # A scrollable list that only materializes rows near the viewport.
  #
  # The builder must produce a node with an id that is stable for the item index
  # (for example `"row-#{index}"`). Pass a fixed `row_height`, or a
  # `Proc(Int32, Float64)` for variable-height rows. Variable heights are
  # resolved once on layout/refresh, so very large lists should use a fixed
  # height or a cheap provider.
  #
  # ```
  # list = Crune::VirtualList.new(
  #   "servers",
  #   1_000,
  #   row_height: 44.0,
  #   builder: ->(index : Int32) { Crune::Text.new("row-#{index}", servers[index]) },
  # )
  #
  # chat = Crune::VirtualList.new(
  #   "messages",
  #   messages.size,
  #   row_height: ->(index : Int32) { messages[index].height },
  #   builder: ->(index : Int32) { message_row(messages[index]) },
  # )
  # ```
  class VirtualList < Node
    FADE_BANDS = 8

    getter item_count : Int32
    getter fixed_row_height : Float64?
    getter row_height_provider : Proc(Int32, Float64)?
    getter overscan : Int32
    getter row_builder : Proc(Int32, Node)
    getter layout_engine : LayoutEngine
    property stick_bottom : Bool
    getter edge_fade : Float64
    getter edge_fade_color : Color

    @cache : Hash(Int32, Node)
    @heights : Array(Float64)
    @offsets : Array(Float64)
    @heights_dirty : Bool
    @last_max_scroll_y : Float64

    def initialize(
      id : String,
      @item_count : Int32,
      *,
      row_height : Float64 | Proc(Int32, Float64),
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
      case row_height
      when Float64
        raise ArgumentError.new("row_height must be positive") if row_height <= 0.0
        @fixed_row_height = row_height
        @row_height_provider = nil
      when Proc(Int32, Float64)
        @fixed_row_height = nil
        @row_height_provider = row_height
      else
        raise ArgumentError.new("row_height must be a positive Float64 or Proc(Int32, Float64)")
      end
      @overscan = Math.max(0, overscan)
      @row_builder = ->(index : Int32) { builder.call(index).as(Node) }
      @layout_engine = layout_engine
      @stick_bottom = stick_bottom
      @edge_fade = Math.max(0.0, edge_fade)
      @edge_fade_color = Color.parse(edge_fade_color) || style.background || Color.from_hex("#0B0F17")
      @cache = Hash(Int32, Node).new
      @heights = [] of Float64
      @offsets = [] of Float64
      @heights_dirty = true
      @scroll_offset_x = 0.0
      @scroll_offset_y = 0.0
      @last_max_scroll_y = 0.0
    end

    # Fixed height, or the first resolved height for variable lists.
    def row_height : Float64
      @fixed_row_height || (@heights.first? || 0.0)
    end

    def row_height_at(index : Int32) : Float64
      return 0.0 if @item_count == 0
      return @fixed_row_height.not_nil! if fixed = @fixed_row_height
      ensure_heights
      @heights[index.clamp(0, @item_count - 1)]
    end

    def item_count=(value : Int32) : Int32
      count = Math.max(0, value)
      if count != @item_count
        @item_count = count
        @heights_dirty = true
      end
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
      @scroll_offset_y = offset_at(index.clamp(0, @item_count))
    end

    # Drop cached rows and recomputed heights. Call this after mutating item
    # data (including row-height data) in place.
    def refresh : Nil
      prune_all
      @heights_dirty = true
    end

    def adopt_retained_state(previous : Node) : Nil
      super
      return unless previous.is_a?(VirtualList)
      @scroll_offset_y = previous.scroll_offset_y
      @last_max_scroll_y = previous.last_max_scroll_y
      @heights_dirty = true
    end

    protected def last_max_scroll_y : Float64
      @last_max_scroll_y
    end

    def post_layout : Nil
      ensure_heights if @row_height_provider
      inset = style.content_inset
      viewport_height = Math.max(0.0, frame.height - inset * 2.0)
      row_width = Math.max(0.0, frame.width - inset * 2.0)
      rows_height =
        if fixed = @fixed_row_height
          @item_count * fixed
        else
          @offsets[@item_count]? || 0.0
        end
      content_height = rows_height + inset * 2.0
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

      first_visible = row_at_y(offset)
      last_visible = row_at_y(offset + viewport_height)
      first = Math.max(0, first_visible - @overscan)
      last = Math.min(@item_count - 1, last_visible + @overscan)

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

        height = height_at(index)
        row.style.width = row_width
        row.style.height = height
        size_changed = (row.frame.width - row_width).abs > 0.01 ||
                       (row.frame.height - height).abs > 0.01
        if newly_built || !was_child || size_changed
          @layout_engine.layout(row, Size.new(row_width, height))
        end

        desired_x = frame.x + inset
        desired_y = frame.y + inset + offset_at(index) - offset
        dx = desired_x - row.frame.x
        dy = desired_y - row.frame.y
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

    private def ensure_heights : Nil
      return unless @heights_dirty
      provider = @row_height_provider
      return unless provider

      heights = Array(Float64).new(@item_count)
      offsets = Array(Float64).new(@item_count + 1)
      offsets << 0.0
      total = 0.0
      @item_count.times do |index|
        height = Math.max(1.0, provider.call(index))
        heights << height
        total += height
        offsets << total
      end
      @heights = heights
      @offsets = offsets
      @heights_dirty = false
    end

    private def height_at(index : Int32) : Float64
      if fixed = @fixed_row_height
        fixed
      else
        ensure_heights
        @heights[index]
      end
    end

    private def offset_at(index : Int32) : Float64
      index = index.clamp(0, @item_count)
      if fixed = @fixed_row_height
        index * fixed
      else
        ensure_heights
        @offsets[index]? || 0.0
      end
    end

    private def row_at_y(y : Float64) : Int32
      if fixed = @fixed_row_height
        (y / fixed).floor.to_i.clamp(0, @item_count - 1)
      else
        ensure_heights
        low = 0
        high = @item_count - 1
        while low < high
          mid = (low + high + 1) // 2
          if (@offsets[mid]? || 0.0) <= y
            low = mid
          else
            high = mid - 1
          end
        end
        low
      end
    end

    private def prune_all : Nil
      @cache.each_value do |row|
        remove(row) if row.parent.try(&.same?(self))
      end
      @cache.clear
    end
  end
end
