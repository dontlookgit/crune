require "json"
require "./events"
require "./text_metrics"

module Crune
  # A small, renderer-independent 8-bit RGBA color.
  struct Color
    WHITE       = Color.new(255, 255, 255)
    BLACK       = Color.new(0, 0, 0)
    TRANSPARENT = Color.new(0, 0, 0, 0)

    getter r : UInt8
    getter g : UInt8
    getter b : UInt8
    getter a : UInt8

    def initialize(r : Int, g : Int, b : Int, a : Int = 255)
      @r = r.clamp(0, 255).to_u8
      @g = g.clamp(0, 255).to_u8
      @b = b.clamp(0, 255).to_u8
      @a = a.clamp(0, 255).to_u8
    end

    # Parse `#rgb`, `#rgba`, `#rrggbb`, or `#rrggbbaa`.
    def self.from_hex(value : String) : self
      hex = value.strip.lchop('#')
      unless hex.size.in?(3, 4, 6, 8)
        raise ArgumentError.new("invalid hex color #{value.inspect}; expected #rgb, #rgba, #rrggbb, or #rrggbbaa")
      end

      if hex.size <= 4
        channels = hex.chars.map { |char| (char.to_s * 2) }
      else
        channels = [] of String
        hex.chars.each_slice(2) do |slice|
          channels << slice.join
        end
      end

      r = channels[0].to_i(16)
      g = channels[1].to_i(16)
      b = channels[2].to_i(16)
      a = channels[3]?.try(&.to_i(16)) || 255
      new(r, g, b, a)
    rescue ex : ArgumentError
      raise ex if ex.message.try(&.starts_with?("invalid hex color"))
      raise ArgumentError.new("invalid hex color #{value.inspect}")
    end

    def self.parse(value : Color | String | Nil) : self?
      case value
      when Color
        value
      when String
        from_hex(value)
      when Nil
        nil
      end
    end

    def with_alpha(alpha : Int) : self
      Color.new(r, g, b, alpha)
    end

    # Multiply the alpha channel, e.g. to dim disabled widgets.
    def fade(factor : Float64) : self
      Color.new(r, g, b, (a.to_f64 * factor.clamp(0.0, 1.0)).round.to_i)
    end

    def lighten(amount : Float64) : self
      t = amount.clamp(0.0, 1.0)
      adjust = ->(channel : UInt8) { (channel.to_f64 + (255.0 - channel.to_f64) * t).round.to_i }
      Color.new(adjust.call(r), adjust.call(g), adjust.call(b), a)
    end

    def darken(amount : Float64) : self
      t = amount.clamp(0.0, 1.0)
      adjust = ->(channel : UInt8) { (channel.to_f64 * (1.0 - t)).round.to_i }
      Color.new(adjust.call(r), adjust.call(g), adjust.call(b), a)
    end

    # Apply an icon tint. Multiply preserves source shading; Replace recolors
    # non-transparent pixels. In both modes the tint alpha multiplies source
    # alpha.
    def tinted(tint : Color, mode : TintMode = TintMode::Multiply) : self
      alpha = (a.to_f64 * tint.a / 255.0).round.to_i
      case mode
      in .replace?
        Color.new(tint.r, tint.g, tint.b, alpha)
      in .multiply?
        Color.new(
          (r.to_f64 * tint.r / 255.0).round.to_i,
          (g.to_f64 * tint.g / 255.0).round.to_i,
          (b.to_f64 * tint.b / 255.0).round.to_i,
          alpha,
        )
      end
    end

    def to_s(io : IO) : Nil
      io << '#' << channel_hex(r) << channel_hex(g) << channel_hex(b)
      io << channel_hex(a) if a < 255
    end

    private def channel_hex(channel : UInt8) : String
      channel.to_s(16).rjust(2, '0').upcase
    end
  end

  # How an image tint combines with source pixels.
  enum TintMode
    # Multiply source RGB by the tint RGB; preserves luminance variation.
    Multiply
    # Replace RGB with the tint color while preserving source alpha.
    Replace

    def self.parse(value : TintMode | Symbol | String) : self
      case value
      when TintMode
        value
      when Symbol
        case value
        when :multiply then Multiply
        when :replace  then Replace
        else
          raise ArgumentError.new("invalid tint mode #{value.inspect}; expected :multiply or :replace")
        end
      else
        case value.downcase
        when "multiply" then Multiply
        when "replace"  then Replace
        else
          raise ArgumentError.new("invalid tint mode #{value.inspect}; expected \"multiply\" or \"replace\"")
        end
      end
    end
  end

  # An axis-aligned rectangle in logical pixels. Values are `Float64` because
  # Yoga and measured GPU text may produce fractional geometry; rasterization
  # only happens at the renderer boundary.
  struct Rect
    include JSON::Serializable

    getter x : Float64
    getter y : Float64
    getter width : Float64
    getter height : Float64

    def initialize(@x : Float64 = 0.0, @y : Float64 = 0.0, @width : Float64 = 0.0, @height : Float64 = 0.0)
    end

    def right : Float64
      x + width
    end

    def bottom : Float64
      y + height
    end

    def contains?(point_x : Float64, point_y : Float64) : Bool
      point_x >= x && point_x < right && point_y >= y && point_y < bottom
    end

    def empty? : Bool
      width <= 0.0 || height <= 0.0
    end

    # Shrink every edge by `amount`, clamped to non-negative extents.
    def inset(amount : Float64) : Rect
      return self if amount <= 0.0
      Rect.new(x + amount, y + amount, Math.max(0.0, width - amount * 2.0), Math.max(0.0, height - amount * 2.0))
    end

    # Intersection with another optional clip rectangle, clamped to non-negative
    # extents. A non-overlapping intersection has zero width or height.
    def intersect(other : Rect?) : Rect
      return self unless other

      left = Math.max(x, other.x)
      top = Math.max(y, other.y)
      right = Math.min(self.right, other.right)
      bottom = Math.min(self.bottom, other.bottom)
      Rect.new(left, top, Math.max(0.0, right - left), Math.max(0.0, bottom - top))
    end

    def to_s(io : IO) : Nil
      io << "Rect(" << x << ", " << y << ", " << width << "x" << height << ')'
    end
  end

  # Interaction state that is part of the agent/accessibility tree.
  class NodeState
    property hovered : Bool
    property focused : Bool
    property pressed : Bool
    # Disabled nodes are skipped by focus cycling and hit testing, ignore
    # clicks, keys, and text input, and render dimmed.
    property disabled : Bool

    def initialize(@hovered : Bool = false, @focused : Bool = false, @pressed : Bool = false, @disabled : Bool = false)
    end

    def active? : Bool
      @hovered || @focused || @pressed
    end

    def reset! : Nil
      @hovered = false
      @focused = false
      @pressed = false
    end
  end

  enum FlexDirection
    Row
    Column

    def self.parse(value : FlexDirection | Symbol | String) : self
      case value
      when FlexDirection
        value
      when Symbol
        case value
        when :row    then Row
        when :column then Column
        else
          raise ArgumentError.new("invalid flex direction #{value.inspect}; expected :row or :column")
        end
      else
        case value.downcase
        when "row"    then Row
        when "column" then Column
        else
          raise ArgumentError.new("invalid flex direction #{value.inspect}; expected \"row\" or \"column\"")
        end
      end
    end

    def to_snake : String
      row? ? "row" : "column"
    end
  end

  # Cross-axis alignment for `align_items` and `align_self`.
  enum Align
    Auto
    Start
    Center
    End
    Stretch
    Baseline
  end

  # Main-axis distribution for `justify_content`.
  enum Justify
    Start
    Center
    End
    SpaceBetween
    SpaceAround
    SpaceEvenly
  end

  # `Absolute` nodes leave the flex flow and are placed by top/right/bottom/left
  # relative to their parent's padding box.
  enum Position
    Relative
    Absolute
  end

  # Mouse cursor shown when the pointer is over a node.
  enum Cursor
    Default
    Pointer
    Text
    Crosshair
    ResizeHorizontal
    ResizeVertical
    NotAllowed

    def self.parse(value : Cursor | Symbol | String) : self
      case value
      when Cursor
        value
      when Symbol
        case value
        when :default                       then Default
        when :pointer, :hand                then Pointer
        when :text, :ibeam                  then Text
        when :crosshair                     then Crosshair
        when :resize_horizontal, :ew_resize then ResizeHorizontal
        when :resize_vertical, :ns_resize   then ResizeVertical
        when :not_allowed, :forbidden       then NotAllowed
        else
          raise ArgumentError.new("invalid cursor #{value.inspect}")
        end
      else
        case value.downcase
        when "default"                        then Default
        when "pointer", "hand"                then Pointer
        when "text", "ibeam"                  then Text
        when "crosshair"                      then Crosshair
        when "resize_horizontal", "ew-resize" then ResizeHorizontal
        when "resize_vertical", "ns-resize"   then ResizeVertical
        when "not_allowed", "forbidden"       then NotAllowed
        else
          raise ArgumentError.new("invalid cursor #{value.inspect}")
        end
      end
    end
  end

  # Horizontal alignment of text inside its content box.
  enum TextAlign
    Start
    Center
    End

    def self.parse(value : TextAlign | Symbol | String) : self
      case value
      when TextAlign
        value
      when Symbol
        case value
        when :start, :left then Start
        when :center       then Center
        when :end, :right  then End
        else
          raise ArgumentError.new("invalid text alignment #{value.inspect}; expected :start, :center, or :end")
        end
      else
        case value.downcase
        when "start", "left" then Start
        when "center"        then Center
        when "end", "right"  then End
        else
          raise ArgumentError.new("invalid text alignment #{value.inspect}; expected \"start\", \"center\", or \"end\"")
        end
      end
    end

    def to_snake : String
      case self
      in .start?  then "start"
      in .center? then "center"
      in .end?    then "end"
      end
    end
  end

  # Coerce enum-like style values given as enum members, symbols, or strings.
  # Symbols and strings accept snake_case (`:space_between`).
  module StyleEnum
    def self.coerce(type : T.class, value : T | Symbol | String) : T forall T
      case value
      when T
        value
      else
        type.parse?(value.to_s) ||
          raise ArgumentError.new("invalid #{type.name.split("::").last.underscore} #{value.inspect}; expected one of #{type.names.map(&.underscore).join(", ")}")
      end
    end
  end

  # Styling shared by every node. The object is mutable so agent scripts can
  # restyle a live tree.
  class Style
    DEFAULT_FOREGROUND = Color.from_hex("#111827")

    property direction : FlexDirection
    property padding : Float64
    property margin : Float64
    property gap : Float64
    property flex_grow : Float64
    property flex_shrink : Float64
    property? flex_wrap : Bool
    property width : Float64?
    property height : Float64?
    property min_width : Float64?
    property max_width : Float64?
    property min_height : Float64?
    property max_height : Float64?
    property align_items : Align
    property align_self : Align
    property justify_content : Justify
    property position : Position
    property top : Float64?
    property right : Float64?
    property bottom : Float64?
    property left : Float64?
    property background : Color?
    property foreground : Color
    property border_color : Color?
    property border_width : Float64
    # Corner radius in logical pixels for backgrounds, borders, and focus rings.
    property radius : Float64
    # Wrap `Text` content onto multiple lines at word boundaries.
    property? text_wrap : Bool
    property font_scale : Int32
    getter font_family : String
    getter font_size : Int32?
    # Horizontal alignment of text inside its content box.
    property text_align : TextAlign
    # Extra horizontal tracking between characters, in logical pixels.
    property letter_spacing : Float64
    # Preferred face weight (100..900). Used to select a registered weight
    # variant such as `"Inter:700"`, falling back to the family face.
    property font_weight : Int32
    # Clamp rendered text to this many lines. Nil means no limit.
    property max_lines : Int32?
    # Append `"..."` when `max_lines` truncates wrapped text.
    property? ellipsis : Bool
    # Paint/hit-test order among siblings. Higher values draw above lower ones.
    property z_index : Int32
    # Cursor shown while the pointer is over this node or its descendants.
    property cursor : Cursor?

    def initialize(
      direction : FlexDirection | Symbol | String = FlexDirection::Column,
      padding : Float64 = 0.0,
      gap : Float64 = 0.0,
      width : Float64? = nil,
      height : Float64? = nil,
      background : Color | String | Nil = nil,
      foreground : Color | String | Nil = nil,
      border : Color | String | Nil = nil,
      border_width : Float64 = 0.0,
      font_scale : Int32 = 2,
      margin : Float64 = 0.0,
      flex_grow : Float64 = 0.0,
      font_family : String = "default",
      font_size : Int32? = nil,
      flex_shrink : Float64 = 0.0,
      flex_wrap : Bool = false,
      min_width : Float64? = nil,
      max_width : Float64? = nil,
      min_height : Float64? = nil,
      max_height : Float64? = nil,
      align_items : Align | Symbol | String = Align::Stretch,
      align_self : Align | Symbol | String = Align::Auto,
      justify_content : Justify | Symbol | String = Justify::Start,
      position : Position | Symbol | String = Position::Relative,
      top : Float64? = nil,
      right : Float64? = nil,
      bottom : Float64? = nil,
      left : Float64? = nil,
      radius : Float64 = 0.0,
      text_wrap : Bool = false,
      text_align : TextAlign | Symbol | String = TextAlign::Start,
      letter_spacing : Float64 = 0.0,
      font_weight : Int32 = 400,
      max_lines : Int32? = nil,
      ellipsis : Bool = false,
      z_index : Int32 = 0,
      cursor : Cursor | Symbol | String | Nil = nil,
    )
      @direction = FlexDirection.parse(direction)
      @padding = validate_non_negative("padding", padding)
      @margin = validate_non_negative("margin", margin)
      @gap = validate_non_negative("gap", gap)
      @flex_grow = validate_non_negative("flex_grow", flex_grow)
      @flex_shrink = validate_non_negative("flex_shrink", flex_shrink)
      @flex_wrap = flex_wrap
      @width = width.try { |value| validate_non_negative("width", value) }
      @height = height.try { |value| validate_non_negative("height", value) }
      @min_width = min_width.try { |value| validate_non_negative("min_width", value) }
      @max_width = max_width.try { |value| validate_non_negative("max_width", value) }
      @min_height = min_height.try { |value| validate_non_negative("min_height", value) }
      @max_height = max_height.try { |value| validate_non_negative("max_height", value) }
      @align_items = StyleEnum.coerce(Align, align_items)
      @align_self = StyleEnum.coerce(Align, align_self)
      @justify_content = StyleEnum.coerce(Justify, justify_content)
      @position = StyleEnum.coerce(Position, position)
      @top = top
      @right = right
      @bottom = bottom
      @left = left
      @background = Color.parse(background)
      @foreground = Color.parse(foreground) || DEFAULT_FOREGROUND
      @border_color = Color.parse(border)
      @border_width = validate_non_negative("border_width", border_width)
      @radius = validate_non_negative("radius", radius)
      @text_wrap = text_wrap
      @text_align = TextAlign.parse(text_align)
      @letter_spacing = letter_spacing
      @font_weight = font_weight.clamp(1, 1000)
      @max_lines = validate_max_lines(max_lines)
      @ellipsis = ellipsis
      @z_index = z_index
      @cursor = cursor.nil? ? nil : Cursor.parse(cursor)
      @font_scale = font_scale
      raise ArgumentError.new("font_scale must be at least 1") if @font_scale < 1
      @font_family = validate_font_family(font_family)
      @font_size = validate_font_size(font_size)
    end

    # Distance from a node's frame edge to its content box: border plus padding.
    # Layout engines, text painting, and the caret all position content here.
    def content_inset : Float64
      @padding + @border_width
    end

    def font_family=(family : String) : String
      @font_family = validate_font_family(family)
    end

    def font_size=(size : Int32?) : Int32?
      @font_size = validate_font_size(size)
    end

    private def validate_font_size(size : Int32?) : Int32?
      if value = size
        raise ArgumentError.new("font_size must be greater than zero") if value < 1
      end
      size
    end

    private def validate_font_family(family : String) : String
      raise ArgumentError.new("font_family must not be empty") if family.empty?
      family
    end

    private def validate_non_negative(name : String, value : Float64) : Float64
      raise ArgumentError.new("#{name} must not be negative") if value < 0.0
      value
    end

    private def validate_max_lines(value : Int32?) : Int32?
      if lines = value
        raise ArgumentError.new("max_lines must be greater than zero") if lines < 1
      end
      value
    end
  end

  # The unified widget and agent-accessibility tree.
  #
  # Every node can carry a label and interaction state, even containers. This
  # makes the same tree useful for layout, rendering, and machine inspection.
  class Node
    getter id : String
    getter role : String
    property label : String
    # Hidden nodes and their subtrees are skipped by rendering and hit testing.
    property visible : Bool = true
    property state : NodeState
    property style : Style
    property frame : Rect
    # Painted/hit-tested clip inherited from ancestor containers, in logical
    # layout coordinates. Recomputed after every layout pass.
    property clip : Rect?
    # Optional scroll metadata for agent inspection.
    property scroll_offset_x : Float64?
    property scroll_offset_y : Float64?
    property content_width : Float64?
    property content_height : Float64?
    getter children : Array(Node)
    getter parent : Node?

    @on_click : Proc(Node, Nil)?
    @on_key : Proc(KeyPress, Nil)?
    @on_focus : Proc(Nil)?
    @on_blur : Proc(Nil)?

    def initialize(@id : String, @role : String, @label : String = "", @style : Style = Style.new)
      raise ArgumentError.new("node id must not be empty") if @id.empty?
      raise ArgumentError.new("node role must not be empty") if @role.empty?

      @state = NodeState.new
      @frame = Rect.new
      @clip = nil
      @scroll_offset_x = nil
      @scroll_offset_y = nil
      @content_width = nil
      @content_height = nil
      @children = [] of Node
      @parent = nil
      @on_click = nil
      @on_key = nil
      @on_focus = nil
      @on_blur = nil
    end

    # Append a child while keeping parent links and traversal invariants intact.
    def add(child : Node) : self
      insert(@children.size, child)
    end

    # Alias for `add`, allowing `box << title << count`.
    def <<(child : Node) : self
      add(child)
    end

    # Insert a child at `index` (0..children.size). Re-inserting an existing
    # child of this node is a no-op; nodes owned by another parent must be
    # detached first. Duplicate IDs are reported by the next `App#layout!`.
    def insert(index : Int32, child : Node) : self
      if child.same?(self)
        raise ArgumentError.new("a node cannot be its own child")
      end

      current = @parent
      while current
        if current.same?(child)
          raise ArgumentError.new("adding #{child.id.inspect} under #{id.inspect} would create a cycle")
        end
        current = current.parent
      end

      if existing_parent = child.parent
        unless existing_parent.same?(self)
          raise ArgumentError.new("node #{child.id.inspect} already has a parent")
        end
        return self if @children.any?(&.same?(child))
      end

      unless 0 <= index <= @children.size
        raise IndexError.new("insert index #{index} out of range 0..#{@children.size}")
      end

      child.attach_to(self)
      @children.insert(index, child)
      self
    end

    # Remove a direct child. Returns true when it was a child of this node.
    def remove(child : Node) : Bool
      index = @children.index(&.same?(child))
      return false unless index

      @children.delete_at(index)
      child.detach_from_parent
      true
    end

    # Remove this node from its parent, if any.
    def detach : self
      @parent.try &.remove(self)
      self
    end

    def clear_children : self
      @children.each(&.detach_from_parent)
      @children.clear
      self
    end

    def replace_children(nodes : Enumerable(Node)) : self
      clear_children
      nodes.each { |node| add(node) }
      self
    end

    def hovered? : Bool
      @state.hovered
    end

    def focused? : Bool
      @state.focused
    end

    def pressed? : Bool
      @state.pressed
    end

    def disabled? : Bool
      @state.disabled
    end

    def disabled=(value : Bool) : Bool
      @state.disabled = value
    end

    # Register a click handler. Both zero-argument and node-argument blocks are
    # accepted (an unused node parameter is simply ignored), and the block's
    # return value is intentionally ignored.
    def on_click(&handler : Node -> _) : Nil
      @on_click = ->(node : Node) { handler.call(node); nil }
    end

    def on_click=(handler : Proc(Node, Nil)) : Nil
      @on_click = handler
    end

    def on_key(&handler : KeyPress -> _) : Nil
      @on_key = ->(event : KeyPress) { handler.call(event); nil }
    end

    def on_key=(handler : Proc(KeyPress, Nil)) : Nil
      @on_key = handler
    end

    def perform_click : Nil
      @on_click.try &.call(self)
    end

    def perform_key(event : KeyPress) : Nil
      @on_key.try &.call(event)
    end

    # Called when this node gains keyboard focus through `App#focus`, a click,
    # or Tab navigation.
    def on_focus(&handler : -> _) : Nil
      @on_focus = -> {
        handler.call
        nil
      }
    end

    # Called when focus leaves this node.
    def on_blur(&handler : -> _) : Nil
      @on_blur = -> {
        handler.call
        nil
      }
    end

    def perform_focus : Nil
      @on_focus.try &.call
    end

    def perform_blur : Nil
      @on_blur.try &.call
    end

    # Depth-first, pre-order traversal including this node.
    def each_node(& : Node ->) : Nil
      stack = [self] of Node
      while node = stack.pop?
        yield node
        node.children.reverse_each { |child| stack << child }
      end
    end

    # Direct children in back-to-front paint order. Higher `z_index` values
    # draw later and win hit testing; equal values preserve insertion order.
    def paint_children : Array(Node)
      return @children unless @children.any? { |child| child.style.z_index != 0 }
      indexed = @children.map_with_index { |child, index| {child.style.z_index, index, child} }
      indexed.sort_by! { |entry| {entry[0], entry[1]} }
      indexed.map { |entry| entry[2] }
    end

    # Depth-first traversal in back-to-front paint order. The last matching
    # node is the topmost one under a point.
    def each_node_paint_order(& : Node ->) : Nil
      stack = [self] of Node
      while node = stack.pop?
        next unless node.visible
        yield node
        node.paint_children.reverse_each { |child| stack << child }
      end
    end

    def find(id : String) : Node?
      stack = [self] of Node
      while node = stack.pop?
        return node if node.id == id
        node.children.reverse_each { |child| stack << child }
      end
      nil
    end

    def node_count : Int32
      count = 0
      each_node { count += 1 }
      count
    end

    # True when this node or an ancestor is disabled.
    def effectively_disabled? : Bool
      node = self
      while node
        return true if node.disabled?
        node = node.parent
      end
      false
    end

    # True when this node and every ancestor is visible.
    def visible_in_tree? : Bool
      node = self
      while node
        return false unless node.visible
        node = node.parent
      end
      true
    end

    # True for nodes that should receive pointer interaction.
    def interactive? : Bool
      return false unless visible_in_tree?
      return false if effectively_disabled?
      @role.in?("button", "text_input") || !@on_click.nil?
    end

    # Nodes that participate in Tab/Shift+Tab focus cycling.
    def focusable? : Bool
      return false unless visible_in_tree?
      return false if effectively_disabled?
      @role.in?("button", "text_input") || !@on_click.nil? || !@on_key.nil?
    end

    # Cursor shown while the pointer is over this node. Explicit `Style#cursor`
    # values inherit from ancestors; otherwise text inputs get an I-beam and
    # interactive nodes or their descendants get a hand.
    def effective_cursor : Cursor
      node = self
      while node
        if cursor = node.style.cursor
          return cursor
        end
        node = node.parent
      end

      node = self
      while node
        return Cursor::Text if node.role == "text_input"
        return Cursor::Pointer if node.interactive?
        node = node.parent
      end
      Cursor::Default
    end

    # Nodes whose `text_for_render` is measured and painted.
    def draws_label? : Bool
      @role.in?("text", "button", "text_input")
    end

    # Extra quads painted after the background/border and before the label,
    # in render-target pixels. `frame` is this node's frame already scaled.
    def decorations(frame : Rect, scale : Float64) : Array(Quad)
      [] of Quad
    end

    # Whether `decorations` can produce anything this frame. Renderers use this
    # to skip an allocation for the common case.
    def has_decorations? : Bool
      false
    end

    # Quads painted after this node's descendants, clipped to `clip` by the
    # caller. Used for scroll edge fades and other foreground overlays.
    def overlays(frame : Rect, scale : Float64, clip : Rect?) : Array(Quad)
      [] of Quad
    end

    # Whether `overlays` can produce anything this frame.
    def has_overlays? : Bool
      false
    end

    # Logical space reserved before the label (e.g. a checkbox's box).
    def label_offset_x : Float64
      0.0
    end

    # Minimum content-box height, independent of the label's text height.
    def min_content_height : Float64
      0.0
    end

    # Natural content size for leaf nodes that are neither text nor containers
    # (images, canvases, shapes). Layout engines use it when no explicit width
    # or height is set. Returns `{width, height}` in logical pixels.
    def intrinsic_size : {Float64, Float64}?
      nil
    end

    # Copy retained, user-driven state from the node this one replaces when a
    # reactive view is rebuilt. Subclasses extend this for their own state.
    def adopt_retained_state(previous : Node) : Nil
      @state.hovered = previous.state.hovered
      @state.focused = previous.state.focused
      @state.pressed = previous.state.pressed
    end

    # Hook called by App after every layout pass, before clips are computed.
    def post_layout : Nil
    end

    # Second layout hook for widgets that must position themselves relative to
    # already-positioned siblings (popups anchored to nodes).
    def late_post_layout : Nil
    end

    def scrollable? : Bool
      false
    end

    def scroll_by(dx : Float64, dy : Float64) : Nil
    end

    def insert_text(text : String) : Nil
    end

    def replace_text(text : String) : Nil
    end

    # IME composition hooks. Plain nodes ignore both.
    def preedit=(text : String) : String
      text
    end

    def commit_preedit(text : String) : Nil
      insert_text(text)
    end

    # Selection/undo hooks for text-like widgets. Plain nodes have no range.
    def selected_text : String?
      nil
    end

    def select_all : Nil
    end

    def select_range(start_index : Int32, end_index : Int32) : Nil
    end

    def delete_selection : Nil
    end

    def undo : Nil
    end

    def redo : Nil
    end

    # Nodes activated (clicked) by Enter/Space while focused.
    def activatable? : Bool
      @role.in?("button", "checkbox", "switch")
    end

    # Character index nearest a logical point, for text widgets. Plain nodes
    # always return zero.
    def index_at(x : Float64, y : Float64) : Int32
      0
    end

    # Hook for app-level theme changes; widgets with extra theme-derived colors
    # override this.
    def theme_changed(old_theme : Theme, new_theme : Theme) : Nil
    end

    # Hook called when app/simulation time advances.
    def advance_time(time : Time::Span) : Nil
    end

    # Recursively translate this node and descendants, used by ScrollView.
    def translate(dx : Float64, dy : Float64) : Nil
      @frame = Rect.new(@frame.x + dx, @frame.y + dy, @frame.width, @frame.height)
      @children.each { |child| child.translate(dx, dy) }
    end

    # Compute inherited clip rectangles. Every container clips its descendants
    # to its own frame inside the border, so children never paint over it; the
    # root is unclipped.
    def apply_clip(inherited : Rect? = nil) : Nil
      @clip = inherited
      return if @children.empty?

      inner = @frame.inset(@style.border_width)
      child_clip = inherited ? inherited.intersect(inner) : inner
      @children.each { |child| child.apply_clip(child_clip) }
    end

    # Text-input integration hooks. Plain text/button nodes use their label.
    def input_value : String?
      nil
    end

    # Value exposed in public JSON snapshots. Secure inputs override this to
    # redact their contents.
    def snapshot_value : String?
      input_value
    end

    # Text copied by the default Ctrl/Cmd+C path. Secure inputs override this
    # so only an explicit selection can be copied.
    def copyable_text : String?
      input_value
    end

    # Checked state for checkbox-like widgets, nil otherwise.
    def checked_value : Bool?
      nil
    end

    # Progress fraction (0..1) for progress-like widgets, nil otherwise.
    def progress_value : Float64?
      nil
    end

    def text_for_render : String
      @label
    end

    # Text used for intrinsic layout measurement. Defaults to the rendered text.
    def measure_text : String
      text_for_render
    end

    def text_color_for_render : Color
      @style.foreground
    end

    # Cursor rectangle in render-target pixels, or nil for non-input nodes.
    def caret_rect(scale : Float64 = 1.0) : Rect?
      nil
    end

    protected def attach_to(parent : Node) : Nil
      @parent = parent
    end

    protected def detach_from_parent : Nil
      @parent = nil
    end
  end

  # A container using row or column flow. Every `Style` option (`padding`,
  # `gap`, `align_items`, `radius`, ...) is accepted as a named argument.
  class Box < Node
    def initialize(id : String, *, label : String = "", role : String = "container", children : Array(Node)? = nil, **style)
      super(id, role, label, Style.new(**style))
      children.try &.each { |child| add(child) }
    end
  end

  # A text leaf. The label is the rendered text and the accessibility name.
  # Pass `text_wrap: true` to wrap at word boundaries within the frame.
  class Text < Node
    def initialize(id : String, text : String = "", *, color : Color | String | Nil = nil, **style)
      super(id, "text", text, Style.new(**{direction: FlexDirection::Row, foreground: color}.merge(style)))
    end

    def text_for_render : String
      width = frame.width - style.content_inset * 2.0
      TextMetrics.layout_text(@label, style, width)
    end

    def measure_text : String
      @label
    end
  end

  # A clickable button leaf.
  class Button < Node
    def initialize(id : String, label : String, **style)
      defaults = {
        direction:  FlexDirection::Row,
        padding:    12.0,
        background: "#2563EB",
        foreground: "#FFFFFF",
      }
      super(id, "button", label, Style.new(**defaults.merge(style)))
    end
  end

  # One axis-aligned, solid-color rectangle ready for batched rasterization.
  # `clip` is in render-target pixels and is enforced by the target backend.
  # A positive `radius` rounds the corners; a positive `stroke` paints only a
  # ring of that width inside the rectangle (rounded borders and focus rings).
  struct Quad
    getter rect : Rect
    getter color : Color
    getter clip : Rect?
    getter radius : Float64
    getter stroke : Float64

    def initialize(@rect : Rect, @color : Color, @clip : Rect? = nil, @radius : Float64 = 0.0, @stroke : Float64 = 0.0)
    end

    def with(*, color : Color = @color, clip : Rect? = @clip) : Quad
      Quad.new(@rect, color, clip, @radius, @stroke)
    end

    # Plain quads are filled pixel-exactly; shaped quads use `coverage`.
    def shaped? : Bool
      @radius > 0.0 || @stroke > 0.0
    end

    def effective_radius : Float64
      @radius.clamp(0.0, Math.min(@rect.width, @rect.height) / 2.0)
    end

    # Antialiased coverage (0..1) of the point (x, y), normally a pixel center,
    # using a rounded-box signed distance field. The WGSL fragment shader uses
    # the same formula, so GPU and software output agree.
    def coverage(x : Float64, y : Float64) : Float64
      half_w = @rect.width / 2.0
      half_h = @rect.height / 2.0
      radius = effective_radius
      qx = (x - (@rect.x + half_w)).abs - (half_w - radius)
      qy = (y - (@rect.y + half_h)).abs - (half_h - radius)
      outside = Math.sqrt(Math.max(qx, 0.0) ** 2 + Math.max(qy, 0.0) ** 2)
      distance = outside + Math.min(Math.max(qx, qy), 0.0) - radius

      fill = (0.5 - distance).clamp(0.0, 1.0)
      return fill if @stroke <= 0.0

      fill * (distance + @stroke + 0.5).clamp(0.0, 1.0)
    end
  end

  struct StateSnapshot
    include JSON::Serializable

    getter hovered : Bool
    getter focused : Bool
    getter pressed : Bool
    # Only emitted when true, so snapshots of enabled trees are unchanged.
    getter disabled : Bool?

    def initialize(@hovered : Bool, @focused : Bool, @pressed : Bool, @disabled : Bool? = nil)
    end

    def self.from(state : NodeState) : self
      new(state.hovered, state.focused, state.pressed, state.disabled ? true : nil)
    end
  end

  # Style fields added after v1.0 are only emitted when they differ from their
  # defaults, keeping older snapshots and their consumers compatible.
  struct StyleSnapshot
    include JSON::Serializable

    getter flex_direction : String
    getter padding : Float64
    getter margin : Float64
    getter gap : Float64
    getter flex_grow : Float64
    getter width : Float64?
    getter height : Float64?
    getter background : String?
    getter foreground : String
    getter border_color : String?
    getter border_width : Float64
    getter font_scale : Int32
    getter font_family : String
    getter font_size : Int32?
    getter flex_shrink : Float64?
    getter flex_wrap : Bool?
    getter min_width : Float64?
    getter max_width : Float64?
    getter min_height : Float64?
    getter max_height : Float64?
    getter align_items : String?
    getter align_self : String?
    getter justify_content : String?
    getter position : String?
    getter top : Float64?
    getter right : Float64?
    getter bottom : Float64?
    getter left : Float64?
    getter radius : Float64?
    getter text_wrap : Bool?
    getter text_align : String?
    getter letter_spacing : Float64?
    getter font_weight : Int32?
    getter max_lines : Int32?
    getter ellipsis : Bool?
    getter z_index : Int32?
    getter cursor : String?

    def initialize(
      @flex_direction : String,
      @padding : Float64,
      @margin : Float64,
      @gap : Float64,
      @flex_grow : Float64,
      @width : Float64?,
      @height : Float64?,
      @background : String?,
      @foreground : String,
      @border_color : String?,
      @border_width : Float64,
      @font_scale : Int32,
      @font_family : String,
      @font_size : Int32?,
      @flex_shrink : Float64? = nil,
      @flex_wrap : Bool? = nil,
      @min_width : Float64? = nil,
      @max_width : Float64? = nil,
      @min_height : Float64? = nil,
      @max_height : Float64? = nil,
      @align_items : String? = nil,
      @align_self : String? = nil,
      @justify_content : String? = nil,
      @position : String? = nil,
      @top : Float64? = nil,
      @right : Float64? = nil,
      @bottom : Float64? = nil,
      @left : Float64? = nil,
      @radius : Float64? = nil,
      @text_wrap : Bool? = nil,
      @text_align : String? = nil,
      @letter_spacing : Float64? = nil,
      @font_weight : Int32? = nil,
      @max_lines : Int32? = nil,
      @ellipsis : Bool? = nil,
      @z_index : Int32? = nil,
      @cursor : String? = nil,
    )
    end

    def self.from(style : Style) : self
      new(
        flex_direction: style.direction.to_snake,
        padding: style.padding,
        margin: style.margin,
        gap: style.gap,
        flex_grow: style.flex_grow,
        width: style.width,
        height: style.height,
        background: style.background.try(&.to_s),
        foreground: style.foreground.to_s,
        border_color: style.border_color.try(&.to_s),
        border_width: style.border_width,
        font_scale: style.font_scale,
        font_family: style.font_family,
        font_size: style.font_size,
        flex_shrink: style.flex_shrink > 0.0 ? style.flex_shrink : nil,
        flex_wrap: style.flex_wrap? ? true : nil,
        min_width: style.min_width,
        max_width: style.max_width,
        min_height: style.min_height,
        max_height: style.max_height,
        align_items: style.align_items.stretch? ? nil : style.align_items.to_s.underscore,
        align_self: style.align_self.auto? ? nil : style.align_self.to_s.underscore,
        justify_content: style.justify_content.start? ? nil : style.justify_content.to_s.underscore,
        position: style.position.relative? ? nil : style.position.to_s.underscore,
        top: style.top,
        right: style.right,
        bottom: style.bottom,
        left: style.left,
        radius: style.radius > 0.0 ? style.radius : nil,
        text_wrap: style.text_wrap? ? true : nil,
        text_align: style.text_align.start? ? nil : style.text_align.to_snake,
        letter_spacing: style.letter_spacing == 0.0 ? nil : style.letter_spacing,
        font_weight: style.font_weight == 400 ? nil : style.font_weight,
        max_lines: style.max_lines,
        ellipsis: style.ellipsis? ? true : nil,
        z_index: style.z_index == 0 ? nil : style.z_index,
        cursor: style.cursor.try(&.to_s.underscore),
      )
    end
  end

  struct NodeSnapshot
    include JSON::Serializable

    getter id : String
    getter role : String
    getter label : String
    getter state : StateSnapshot
    getter frame : Rect
    getter clip : Rect?
    getter value : String?
    getter checked : Bool?
    getter progress : Float64?
    getter scroll_offset_x : Float64?
    getter scroll_offset_y : Float64?
    getter content_width : Float64?
    getter content_height : Float64?
    getter style : StyleSnapshot
    getter children : Array(NodeSnapshot)

    def initialize(
      @id : String,
      @role : String,
      @label : String,
      @state : StateSnapshot,
      @frame : Rect,
      @clip : Rect?,
      @value : String?,
      @scroll_offset_x : Float64?,
      @scroll_offset_y : Float64?,
      @content_width : Float64?,
      @content_height : Float64?,
      @style : StyleSnapshot,
      @children : Array(NodeSnapshot),
      @checked : Bool? = nil,
      @progress : Float64? = nil,
    )
    end

    def self.from(node : Node) : self
      new(
        id: node.id,
        role: node.role,
        label: node.label,
        state: StateSnapshot.from(node.state),
        frame: node.frame,
        clip: node.clip,
        value: node.snapshot_value,
        checked: node.checked_value,
        progress: node.progress_value,
        scroll_offset_x: node.scroll_offset_x,
        scroll_offset_y: node.scroll_offset_y,
        content_width: node.content_width,
        content_height: node.content_height,
        style: StyleSnapshot.from(node.style),
        children: node.children.map { |child| from(child) },
      )
    end
  end

  struct ViewportSnapshot
    include JSON::Serializable

    getter width : Float64
    getter height : Float64

    def initialize(@width : Float64, @height : Float64)
    end
  end

  # Serialized, fully laid-out UI tree intended for agents and test harnesses.
  #
  # ```
  # File.write("tree.json", app.tree_snapshot.to_pretty_json)
  # ```
  struct TreeSnapshot
    include JSON::Serializable

    getter viewport : ViewportSnapshot
    getter root : NodeSnapshot

    def initialize(@viewport : ViewportSnapshot, @root : NodeSnapshot)
    end

    def self.from(root : Node, width : Float64, height : Float64) : self
      new(
        viewport: ViewportSnapshot.new(width, height),
        root: NodeSnapshot.from(root),
      )
    end
  end
end
