require "../node"

module Crune
  # Where a `Popup` is placed relative to its anchor.
  enum PopupPlacement
    BottomStart
    BottomEnd
    TopStart
    TopEnd
    RightStart
    LeftStart
    Center

    def self.parse(value : PopupPlacement | Symbol | String) : self
      case value
      when PopupPlacement
        value
      when Symbol
        case value
        when :bottom_start then BottomStart
        when :bottom_end   then BottomEnd
        when :top_start    then TopStart
        when :top_end      then TopEnd
        when :right_start  then RightStart
        when :left_start   then LeftStart
        when :center       then Center
        else
          raise ArgumentError.new("invalid popup placement #{value.inspect}")
        end
      else
        case value.downcase
        when "bottom_start", "bottom-start" then BottomStart
        when "bottom_end", "bottom-end"     then BottomEnd
        when "top_start", "top-start"       then TopStart
        when "top_end", "top-end"           then TopEnd
        when "right_start", "right-start"   then RightStart
        when "left_start", "left-start"     then LeftStart
        when "center"                       then Center
        else
          raise ArgumentError.new("invalid popup placement #{value.inspect}")
        end
      end
    end
  end

  # A full-size absolute layer for modals, popups, and other overlaid content.
  # Higher `z_index` draws above normal siblings.
  class Overlay < Box
    def initialize(
      id : String,
      *,
      label : String = "",
      z_index : Int32 = 1000,
      background : Color | String | Nil = nil,
      **style_options,
    )
      defaults = {
        direction:  FlexDirection::Column,
        position:   Position::Absolute,
        top:        0.0,
        left:       0.0,
        right:      0.0,
        bottom:     0.0,
        z_index:    z_index,
        background: background,
      }
      options = defaults.merge({label: label, role: "overlay"}).merge(style_options)
      super(id, **options)
    end
  end

  # An anchored floating panel. Position it with `open(anchor)`, `open(anchor_id)`,
  # or `open_at(x, y)` for a context menu. Hidden until opened.
  class Popup < Box
    property anchor : Node?
    property anchor_id : String?
    property placement : PopupPlacement
    property gap : Float64
    property offset_x : Float64
    property offset_y : Float64

    @point : {Float64, Float64}?

    def initialize(
      id : String,
      *,
      label : String = "",
      anchor : Node? = nil,
      anchor_id : String? = nil,
      placement : PopupPlacement | Symbol | String = PopupPlacement::BottomStart,
      gap : Float64 = 4.0,
      offset_x : Float64 = 0.0,
      offset_y : Float64 = 0.0,
      **style_options,
    )
      defaults = {
        direction:  FlexDirection::Column,
        position:   Position::Absolute,
        z_index:    900,
        background: "#151B26",
        foreground: "#F8FAFC",
        border:     "#2A3445",
        radius:     10.0,
        padding:    8.0,
        gap:        4.0,
      }
      options = defaults.merge({label: label, role: "popup"}).merge(style_options)
      super(id, **options)
      @anchor = anchor
      @anchor_id = anchor_id
      @placement = PopupPlacement.parse(placement)
      @gap = gap
      @offset_x = offset_x
      @offset_y = offset_y
      @point = nil
      @visible = false
    end

    def open? : Bool
      visible
    end

    def open(anchor : Node) : Nil
      @anchor = anchor
      @anchor_id = nil
      @point = nil
      self.visible = true
    end

    def open(anchor_id : String) : Nil
      @anchor = nil
      @anchor_id = anchor_id
      @point = nil
      self.visible = true
    end

    def open_at(x : Float64, y : Float64) : Nil
      @anchor = nil
      @anchor_id = nil
      @point = {x, y}
      self.visible = true
    end

    def close : Nil
      self.visible = false
    end

    # Anchors are positioned after every other widget has run `post_layout`.
    def late_post_layout : Nil
      return unless visible

      width = frame.width
      height = frame.height
      x = 0.0
      y = 0.0

      if point = @point
        x = point[0] + @offset_x
        y = point[1] + @offset_y
      elsif target = anchor_node
        anchor = target.frame
        x, y = position_for(anchor, width, height)
      else
        return
      end

      root = tree_root.frame
      max_x = Math.max(root.x, root.right - width)
      max_y = Math.max(root.y, root.bottom - height)
      x = x.clamp(root.x, max_x)
      y = y.clamp(root.y, max_y)

      dx = x - frame.x
      dy = y - frame.y
      translate(dx, dy) unless dx == 0.0 && dy == 0.0
    end

    def anchor_node : Node?
      @anchor || @anchor_id.try { |id| tree_root.find(id) }
    end

    private def position_for(anchor : Rect, width : Float64, height : Float64) : {Float64, Float64}
      case @placement
      when .bottom_start?
        {anchor.x + @offset_x, anchor.bottom + @gap + @offset_y}
      when .bottom_end?
        {anchor.right - width + @offset_x, anchor.bottom + @gap + @offset_y}
      when .top_start?
        {anchor.x + @offset_x, anchor.y - height - @gap + @offset_y}
      when .top_end?
        {anchor.right - width + @offset_x, anchor.y - height - @gap + @offset_y}
      when .right_start?
        {anchor.right + @gap + @offset_x, anchor.y + @offset_y}
      when .left_start?
        {anchor.x - width - @gap + @offset_x, anchor.y + @offset_y}
      when .center?
        {
          anchor.x + (anchor.width - width) / 2.0 + @offset_x,
          anchor.y + (anchor.height - height) / 2.0 + @offset_y,
        }
      else
        {anchor.x, anchor.bottom + @gap}
      end
    end

    private def tree_root : Node
      node = self
      while parent = node.parent
        node = parent
      end
      node
    end
  end

  # One row in a `Menu`.
  record MenuItem,
    label : String,
    action : Proc(Nil)? = nil,
    disabled : Bool = false

  # A popup list of clickable items. Use `open(anchor)` for a dropdown or
  # `open_at(x, y)` for a context menu.
  class Menu < Popup
    getter items : Array(MenuItem)

    @on_select : Proc(Int32, MenuItem, Nil)?

    def initialize(
      id : String,
      items : Array(MenuItem),
      *,
      width : Float64 = 180.0,
      on_select : Proc(Int32, MenuItem, Nil)? = nil,
      **style_options,
    )
      defaults = {width: width, padding: 4.0, gap: 2.0}
      options = defaults.merge(style_options)
      super(id, **options)
      @items = items
      @on_select = on_select
      build_items
    end

    def items=(items : Array(MenuItem)) : Array(MenuItem)
      @items = items
      build_items
      items
    end

    def on_select(&handler : Int32, MenuItem -> _) : Nil
      @on_select = ->(index : Int32, item : MenuItem) {
        handler.call(index, item)
        nil
      }
    end

    private def build_items : Nil
      clear_children
      @items.each_with_index do |item, index|
        add(build_item(index, item))
      end
    end

    private def build_item(index : Int32, item : MenuItem) : Box
      item_id = "#{id}-item-#{index}"
      row = Box.new(
        item_id,
        direction: FlexDirection::Row,
        padding: 8.0,
        radius: 6.0,
        background: style.background || "#1E293B",
        foreground: style.foreground,
      )
      row << Text.new("#{item_id}-label", item.label, color: style.foreground)
      row.disabled = item.disabled
      unless item.disabled
        row.on_click do |_node|
          select_item(index)
        end
      end
      row
    end

    private def select_item(index : Int32) : Nil
      item = @items[index]
      item.action.try &.call
      @on_select.try &.call(index, item)
      close
    end
  end

  # A dimmed backdrop with a centered panel. Add content to `panel`.
  #
  # ```
  # modal = Crune::Modal.new("about", width: 360.0, height: 220.0)
  # modal.panel << Crune::Text.new("title", "About Crune")
  # modal.open
  # ```
  class Modal < Overlay
    getter panel : Box
    property close_on_backdrop : Bool
    @on_close : Proc(Nil)?

    def initialize(
      id : String,
      *,
      label : String = "",
      width : Float64 = 420.0,
      height : Float64 = 300.0,
      close_on_backdrop : Bool = true,
      panel_background : Color | String | Nil = nil,
      panel_foreground : Color | String | Nil = nil,
      panel_border : Color | String | Nil = nil,
      panel_radius : Float64 = 12.0,
      **style_options,
    )
      defaults = {
        background:      Color::BLACK.with_alpha(160),
        align_items:     Align::Center,
        justify_content: Justify::Center,
        padding:         24.0,
        z_index:         2000,
      }
      options = defaults.merge({label: label, role: "modal"}).merge(style_options)
      super(id, **options)
      @close_on_backdrop = close_on_backdrop
      @on_close = nil
      @panel = Box.new(
        "#{id}-panel",
        direction: FlexDirection::Column,
        width: width,
        height: height,
        padding: 20.0,
        gap: 12.0,
        background: panel_background || "#151B26",
        foreground: panel_foreground || "#F8FAFC",
        border: panel_border || "#2A3445",
        border_width: 1.0,
        radius: panel_radius,
      )
      # Absorb clicks inside the panel so they do not reach the backdrop.
      @panel.on_click { |_node| nil }
      add(@panel)
      self.on_click do |_node|
        close if @close_on_backdrop
      end
      @visible = false
    end

    def open? : Bool
      visible
    end

    def open : Nil
      self.visible = true
    end

    def close : Nil
      return unless visible
      self.visible = false
      @on_close.try &.call
    end

    def on_close(&handler : -> _) : Nil
      @on_close = -> {
        handler.call
        nil
      }
    end
  end
end
