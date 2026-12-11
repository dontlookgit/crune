require "./app"
require "./theme"
require "./widgets/scroll_view"
require "./widgets/text_input"

module Crune
  # Create an app using the compact block DSL.
  #
  # ```
  # app = Crune.app(title: "Counter", width: 400, height: 300) do
  #   text "Counter", font_size: 32
  #   button "Increment" do
  #     # …
  #   end
  # end
  # ```
  def self.app(
    title : String = "Crune",
    width : Int32 = 640,
    height : Int32 = 480,
    *,
    theme : Theme = Theme.dark,
    renderer : Renderer = WgpuRenderer.new,
    layout_engine : LayoutEngine = YogaLayoutEngine.new,
    &block
  ) : App
    builder = DSL.new(theme)
    with builder yield
    app = App.new(builder.root, width: width, height: height, layout_engine: layout_engine, renderer: renderer)
    app.title = title
    app.theme = theme
    app
  end

  # Builder used by `Crune.app`.
  class DSL
    getter root : Box
    getter theme : Theme

    @stack = [] of Node
    @auto_id = 0

    def initialize(@theme : Theme)
      @root = Box.new(
        id: "root",
        direction: :column,
        padding: 24.0,
        gap: 12.0,
        background: theme.background,
        foreground: theme.text,
      )
      @stack << @root
    end

    def column(
      *,
      id : String? = nil,
      label : String = "",
      padding : Float64 = 0.0,
      gap : Float64 = 12.0,
      margin : Float64 = 0.0,
      width : Float64? = nil,
      height : Float64? = nil,
      flex_grow : Float64 = 0.0,
      background : Color | String | Nil = nil,
      border : Color | String | Nil = nil,
      border_width : Float64 = 0.0,
      font_family : String = "default",
      font_size : Int32? = nil,
      &block
    ) : Box
      node = Box.new(
        id: id || auto_id("column"),
        label: label,
        direction: :column,
        padding: padding,
        gap: gap,
        margin: margin,
        width: width,
        height: height,
        flex_grow: flex_grow,
        background: background,
        foreground: theme.text,
        border: border,
        border_width: border_width,
        font_family: font_family,
        font_size: font_size,
      )
      add(node)
      @stack << node
      begin
        with self yield
      ensure
        @stack.pop
      end
      node
    end

    def row(
      *,
      id : String? = nil,
      label : String = "",
      padding : Float64 = 0.0,
      gap : Float64 = 12.0,
      margin : Float64 = 0.0,
      width : Float64? = nil,
      height : Float64? = nil,
      flex_grow : Float64 = 0.0,
      background : Color | String | Nil = nil,
      border : Color | String | Nil = nil,
      border_width : Float64 = 0.0,
      font_family : String = "default",
      font_size : Int32? = nil,
      &block
    ) : Box
      node = Box.new(
        id: id || auto_id("row"),
        label: label,
        direction: :row,
        padding: padding,
        gap: gap,
        margin: margin,
        width: width,
        height: height,
        flex_grow: flex_grow,
        background: background,
        foreground: theme.text,
        border: border,
        border_width: border_width,
        font_family: font_family,
        font_size: font_size,
      )
      add(node)
      @stack << node
      begin
        with self yield
      ensure
        @stack.pop
      end
      node
    end

    def box(
      *,
      id : String? = nil,
      label : String = "",
      direction : FlexDirection | Symbol | String = FlexDirection::Column,
      padding : Float64 = 0.0,
      gap : Float64 = 0.0,
      margin : Float64 = 0.0,
      width : Float64? = nil,
      height : Float64? = nil,
      flex_grow : Float64 = 0.0,
      background : Color | String | Nil = nil,
      border : Color | String | Nil = nil,
      border_width : Float64 = 0.0,
      font_family : String = "default",
      font_size : Int32? = nil,
      &block
    ) : Box
      node = Box.new(
        id: id || auto_id("box"),
        label: label,
        direction: direction,
        padding: padding,
        gap: gap,
        margin: margin,
        width: width,
        height: height,
        flex_grow: flex_grow,
        background: background || theme.surface,
        foreground: theme.text,
        border: border,
        border_width: border_width,
        font_family: font_family,
        font_size: font_size,
      )
      add(node)
      @stack << node
      begin
        with self yield
      ensure
        @stack.pop
      end
      node
    end

    def text(
      content : String,
      *,
      id : String? = nil,
      color : Color | String | Nil = nil,
      font_family : String = "default",
      font_size : Int32? = nil,
      font_scale : Int32 = 2,
      padding : Float64 = 0.0,
      margin : Float64 = 0.0,
      width : Float64? = nil,
      height : Float64? = nil,
      background : Color | String | Nil = nil,
    ) : Text
      node = Text.new(
        id: id || auto_id("text"),
        text: content,
        color: color || theme.text,
        font_family: font_family,
        font_size: font_size,
        font_scale: font_scale,
        padding: padding,
        margin: margin,
        width: width,
        height: height,
        background: background,
      )
      add(node)
    end

    def button(
      label : String,
      *,
      id : String? = nil,
      font_family : String = "default",
      font_size : Int32? = nil,
      font_scale : Int32 = 2,
      padding : Float64 = 12.0,
      margin : Float64 = 0.0,
      width : Float64? = nil,
      height : Float64? = nil,
      flex_grow : Float64 = 0.0,
      background : Color | String | Nil = nil,
      foreground : Color | String | Nil = nil,
      border : Color | String | Nil = nil,
      border_width : Float64 = 0.0,
    ) : Button
      add(Button.new(
        id: id || auto_id("button"),
        label: label,
        font_family: font_family,
        font_size: font_size,
        font_scale: font_scale,
        padding: padding,
        margin: margin,
        width: width,
        height: height,
        flex_grow: flex_grow,
        background: background || theme.primary,
        foreground: foreground || Color::WHITE,
        border: border,
        border_width: border_width,
      ))
    end

    def button(
      label : String,
      *,
      id : String? = nil,
      font_family : String = "default",
      font_size : Int32? = nil,
      font_scale : Int32 = 2,
      padding : Float64 = 12.0,
      margin : Float64 = 0.0,
      width : Float64? = nil,
      height : Float64? = nil,
      flex_grow : Float64 = 0.0,
      background : Color | String | Nil = nil,
      foreground : Color | String | Nil = nil,
      border : Color | String | Nil = nil,
      border_width : Float64 = 0.0,
      &block
    ) : Button
      node = button(
        label,
        id: id,
        font_family: font_family,
        font_size: font_size,
        font_scale: font_scale,
        padding: padding,
        margin: margin,
        width: width,
        height: height,
        flex_grow: flex_grow,
        background: background,
        foreground: foreground,
        border: border,
        border_width: border_width,
      )
      node.on_click { |_node| block.call }
      node
    end

    def text_input(
      placeholder : String = "",
      *,
      id : String? = nil,
      value : String = "",
      font_family : String = "default",
      font_size : Int32? = nil,
      font_scale : Int32 = 2,
      padding : Float64 = 10.0,
      margin : Float64 = 0.0,
      width : Float64? = nil,
      height : Float64? = nil,
      flex_grow : Float64 = 0.0,
      background : Color | String | Nil = nil,
      foreground : Color | String | Nil = nil,
      border : Color | String | Nil = nil,
      border_width : Float64 = 1.0,
      placeholder_color : Color | String | Nil = nil,
    ) : TextInput
      node = TextInput.new(
        id: id || auto_id("input"),
        placeholder: placeholder,
        value: value,
        font_family: font_family,
        font_size: font_size,
        font_scale: font_scale,
        padding: padding,
        margin: margin,
        width: width,
        height: height,
        flex_grow: flex_grow,
        background: background || theme.surface,
        foreground: foreground || theme.text,
        border: border || theme.border,
        border_width: border_width,
        placeholder_color: placeholder_color || theme.text_muted,
      )
      add(node)
    end

    def scroll_view(
      *,
      id : String? = nil,
      label : String = "",
      direction : FlexDirection | Symbol | String = FlexDirection::Column,
      padding : Float64 = 0.0,
      gap : Float64 = 0.0,
      margin : Float64 = 0.0,
      width : Float64? = nil,
      height : Float64? = nil,
      flex_grow : Float64 = 0.0,
      background : Color | String | Nil = nil,
      border : Color | String | Nil = nil,
      border_width : Float64 = 1.0,
      font_family : String = "default",
      font_size : Int32? = nil,
      scroll_x : Float64 = 0.0,
      scroll_y : Float64 = 0.0,
      &block
    ) : ScrollView
      node = ScrollView.new(
        id: id || auto_id("scroll"),
        label: label,
        direction: direction,
        padding: padding,
        gap: gap,
        margin: margin,
        width: width,
        height: height,
        flex_grow: flex_grow,
        background: background || theme.surface,
        foreground: theme.text,
        border: border || theme.border,
        border_width: border_width,
        font_family: font_family,
        font_size: font_size,
        scroll_x: scroll_x,
        scroll_y: scroll_y,
      )
      add(node)
      @stack << node
      begin
        with self yield
      ensure
        @stack.pop
      end
      node
    end

    def spacer(
      *,
      id : String? = nil,
      width : Float64? = nil,
      height : Float64? = nil,
      flex_grow : Float64 = 1.0,
    ) : Box
      add(Box.new(
        id: id || auto_id("spacer"),
        direction: :column,
        width: width,
        height: height,
        flex_grow: flex_grow,
      ))
    end

    private def add(node : Node) : Node
      @stack.last.add(node)
      node
    end

    private def auto_id(prefix : String) : String
      @auto_id += 1
      "#{prefix}-#{@auto_id}"
    end
  end
end
