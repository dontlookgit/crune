require "json"
require "./events"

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

    def to_s(io : IO) : Nil
      io << '#' << channel_hex(r) << channel_hex(g) << channel_hex(b)
      io << channel_hex(a) if a < 255
    end

    private def channel_hex(channel : UInt8) : String
      channel.to_s(16).rjust(2, '0').upcase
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

    def initialize(@hovered : Bool = false, @focused : Bool = false, @pressed : Bool = false)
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

  # Styling shared by every node. The object is mutable so agent scripts can
  # restyle a live tree.
  class Style
    DEFAULT_FOREGROUND = Color.from_hex("#111827")

    property direction : FlexDirection
    property padding : Float64
    property margin : Float64
    property gap : Float64
    property flex_grow : Float64
    property width : Float64?
    property height : Float64?
    property background : Color?
    property foreground : Color
    property border_color : Color?
    property border_width : Float64
    property font_scale : Int32
    getter font_family : String
    getter font_size : Int32?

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
    )
      @direction = FlexDirection.parse(direction)
      @padding = validate_non_negative("padding", padding)
      @margin = validate_non_negative("margin", margin)
      @gap = validate_non_negative("gap", gap)
      @flex_grow = validate_non_negative("flex_grow", flex_grow)
      @width = width.try { |value| validate_non_negative("width", value) }
      @height = height.try { |value| validate_non_negative("height", value) }
      @background = Color.parse(background)
      @foreground = Color.parse(foreground) || DEFAULT_FOREGROUND
      @border_color = Color.parse(border)
      @border_width = validate_non_negative("border_width", border_width)
      @font_scale = font_scale
      raise ArgumentError.new("font_scale must be at least 1") if @font_scale < 1
      @font_family = validate_font_family(font_family)
      @font_size = validate_font_size(font_size)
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
  end

  # The unified widget and agent-accessibility tree.
  #
  # Every node can carry a label and interaction state, even containers. This
  # makes the same tree useful for layout, rendering, and machine inspection.
  class Node
    getter id : String
    getter role : String
    property label : String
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
    end

    # Append a child while keeping parent links and traversal invariants intact.
    def add(child : Node) : self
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
        return self if @children.includes?(child)
      end

      child.attach_to(self)
      @children << child
      self
    end

    # Alias for `add`, allowing `box << title << count`.
    def <<(child : Node) : self
      add(child)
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

    # Depth-first, pre-order traversal including this node.
    def each_node(& : Node ->) : Nil
      stack = [self] of Node
      while node = stack.pop?
        yield node
        node.children.reverse_each { |child| stack << child }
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

    # True for nodes that should receive pointer interaction.
    def interactive? : Bool
      @role.in?("button", "text_input") || !@on_click.nil?
    end

    # Nodes that participate in Tab/Shift+Tab focus cycling.
    def focusable? : Bool
      @role.in?("button", "text_input") || !@on_click.nil? || !@on_key.nil?
    end

    # Hook called by App after every layout pass, before clips are computed.
    def post_layout : Nil
    end

    def scrollable? : Bool
      false
    end

    def scroll_by(dx : Float64, dy : Float64) : Nil
    end

    def insert_text(text : String) : Nil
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
    # to its own frame; the root is unclipped.
    def apply_clip(inherited : Rect? = nil) : Nil
      @clip = inherited
      return if @children.empty?

      child_clip = inherited ? inherited.intersect(@frame) : @frame
      @children.each { |child| child.apply_clip(child_clip) }
    end

    # Text-input integration hooks. Plain text/button nodes use their label.
    def input_value : String?
      nil
    end

    def text_for_render : String
      @label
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
  end

  # A container using row or column flow.
  class Box < Node
    def initialize(
      id : String,
      *,
      label : String = "",
      direction : FlexDirection | Symbol | String = FlexDirection::Column,
      padding : Float64 = 0.0,
      margin : Float64 = 0.0,
      gap : Float64 = 0.0,
      flex_grow : Float64 = 0.0,
      width : Float64? = nil,
      height : Float64? = nil,
      background : Color | String | Nil = nil,
      foreground : Color | String | Nil = nil,
      border : Color | String | Nil = nil,
      border_width : Float64 = 0.0,
      font_scale : Int32 = 2,
      font_family : String = "default",
      font_size : Int32? = nil,
      children : Array(Node)? = nil,
    )
      style = Style.new(
        direction: direction,
        padding: padding,
        margin: margin,
        gap: gap,
        flex_grow: flex_grow,
        width: width,
        height: height,
        background: background,
        foreground: foreground,
        border: border,
        border_width: border_width,
        font_scale: font_scale,
        font_family: font_family,
        font_size: font_size,
      )
      super(id, "container", label, style)
      children.try &.each { |child| add(child) }
    end
  end

  # A text leaf. The label is the rendered text and the accessibility name.
  class Text < Node
    def initialize(
      id : String,
      text : String = "",
      *,
      font_scale : Int32 = 2,
      padding : Float64 = 0.0,
      margin : Float64 = 0.0,
      flex_grow : Float64 = 0.0,
      width : Float64? = nil,
      height : Float64? = nil,
      color : Color | String | Nil = nil,
      background : Color | String | Nil = nil,
      font_family : String = "default",
      font_size : Int32? = nil,
    )
      style = Style.new(
        direction: :row,
        padding: padding,
        margin: margin,
        flex_grow: flex_grow,
        width: width,
        height: height,
        background: background,
        foreground: color,
        font_scale: font_scale,
        font_family: font_family,
        font_size: font_size,
      )
      super(id, "text", text, style)
    end
  end

  # A clickable button leaf.
  class Button < Node
    def initialize(
      id : String,
      label : String,
      *,
      font_scale : Int32 = 2,
      padding : Float64 = 12.0,
      margin : Float64 = 0.0,
      flex_grow : Float64 = 0.0,
      width : Float64? = nil,
      height : Float64? = nil,
      background : Color | String | Nil = "#2563EB",
      foreground : Color | String | Nil = "#FFFFFF",
      border : Color | String | Nil = nil,
      border_width : Float64 = 0.0,
      font_family : String = "default",
      font_size : Int32? = nil,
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
        font_scale: font_scale,
        font_family: font_family,
        font_size: font_size,
      )
      super(id, "button", label, style)
    end
  end

  struct StateSnapshot
    include JSON::Serializable

    getter hovered : Bool
    getter focused : Bool
    getter pressed : Bool

    def initialize(@hovered : Bool, @focused : Bool, @pressed : Bool)
    end

    def self.from(state : NodeState) : self
      new(state.hovered, state.focused, state.pressed)
    end
  end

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
        value: node.input_value,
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
