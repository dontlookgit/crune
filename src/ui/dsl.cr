require "./app"
require "./theme"
require "./widgets/scroll_view"
require "./widgets/text_input"
require "./widgets/controls"

module Crune
  # Create an app from a static tree built with the block DSL. Mutate nodes
  # directly afterwards (`node.label = ...`, `box.add(...)`), or use
  # `Crune.view` to rebuild the tree from state instead.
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
    app = App.new(builder.root, width: width, height: height, layout_engine: layout_engine, renderer: renderer, theme: theme)
    app.title = title
    app
  end

  # Create a reactive app. The block is a view of your state: Crune runs it
  # once to build the tree and again after any click, key, or text input (or
  # `app.invalidate!`). Nodes keep their retained state (focus, hover, scroll,
  # in-progress text edits) across rebuilds when their id stays the same.
  #
  # ```
  # todos = [] of String
  # app = Crune.view("Todo", 400, 300) do
  #   todos.each_with_index { |todo, index| text todo, id: "todo-#{index}" }
  #   button "Add", id: "add" { todos << "Item #{todos.size + 1}" }
  # end
  # ```
  #
  # Accepts the same arguments as `Crune.app`. Give list items stable ids
  # (derived from your data, not their position) so state follows the item.
  macro view(*args, **options, &block)
    ::Crune.build_view({{args.splat}}{% if args.size > 0 && options.size > 0 %}, {% end %}{{options.double_splat}}) do |%ui|
      %ui.compose do
        {{block.body}}
      end
      nil
    end
  end

  # :nodoc:
  # Implementation of `Crune.view`, taking the view as a builder proc.
  def self.build_view(
    title : String = "Crune",
    width : Int32 = 640,
    height : Int32 = 480,
    *,
    theme : Theme = Theme.dark,
    renderer : Renderer = WgpuRenderer.new,
    layout_engine : LayoutEngine = YogaLayoutEngine.new,
    &block : DSL -> Nil
  ) : App
    builder = ->(active_theme : Theme) do
      dsl = DSL.new(active_theme)
      block.call(dsl)
      dsl.root.as(Node)
    end
    app = App.new(builder.call(theme), width: width, height: height, layout_engine: layout_engine, renderer: renderer, theme: theme)
    app.title = title
    app.view = builder
    app
  end

  # Builder used by `Crune.app` and `Crune.view`.
  #
  # Every container and widget method accepts any `Style` option as a named
  # argument (`padding:`, `gap:`, `align_items:`, `justify_content:`,
  # `min_width:`, `position:`, `radius:`, `text_wrap:`, ...). Theme tokens supply
  # the defaults.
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

    # Evaluate a block with this builder as the implicit receiver.
    def compose(&)
      with self yield
    end

    # A vertical stack. Defaults to a 12px gap.
    def column(*, id : String? = nil, label : String = "", **style, &)
      defaults = {direction: FlexDirection::Column, gap: 12.0, foreground: theme.text}
      container(Box.new(id || auto_id("column"), **defaults.merge(style).merge({label: label}))) { with self yield }
    end

    # A horizontal stack. Defaults to a 12px gap.
    def row(*, id : String? = nil, label : String = "", **style, &)
      defaults = {direction: FlexDirection::Row, gap: 12.0, foreground: theme.text}
      container(Box.new(id || auto_id("row"), **defaults.merge(style).merge({label: label}))) { with self yield }
    end

    # A surface card with the theme's background and corner radius.
    def box(*, id : String? = nil, label : String = "", **style, &)
      defaults = {background: theme.surface, foreground: theme.text, radius: theme.radius}
      container(Box.new(id || auto_id("box"), **defaults.merge(style).merge({label: label}))) { with self yield }
    end

    def text(content : String, *, id : String? = nil, color : Color | String | Nil = nil, **style) : Text
      add(Text.new(id || auto_id("text"), content, **style.merge({color: color || theme.text})))
    end

    def button(label : String, *, id : String? = nil, disabled : Bool = false, **style) : Button
      defaults = {background: theme.primary, foreground: Color::WHITE, radius: theme.control_radius}
      disable(add(Button.new(id || auto_id("button"), label, **defaults.merge(style))), disabled)
    end

    # A button whose block runs on click (or Enter/Space while focused).
    def button(label : String, *, id : String? = nil, disabled : Bool = false, **style, &block) : Button
      node = button(label, **style.merge({id: id, disabled: disabled}))
      node.on_click { |_node| block.call }
      node
    end

    def text_input(
      placeholder : String = "",
      *,
      id : String? = nil,
      value : String = "",
      placeholder_color : Color | String | Nil = nil,
      disabled : Bool = false,
      **style,
    ) : TextInput
      defaults = {
        background: theme.surface,
        foreground: theme.text,
        border:     theme.border,
        radius:     theme.control_radius,
      }
      options = defaults.merge(style).merge({value: value, placeholder_color: placeholder_color || theme.text_muted})
      disable(add(TextInput.new(id || auto_id("input"), placeholder, **options)), disabled)
    end

    # A text input whose block receives the new value after every edit.
    def text_input(
      placeholder : String = "",
      *,
      id : String? = nil,
      value : String = "",
      placeholder_color : Color | String | Nil = nil,
      disabled : Bool = false,
      **style,
      &block : String -> _
    ) : TextInput
      node = text_input(placeholder, **style.merge({id: id, value: value, placeholder_color: placeholder_color, disabled: disabled}))
      node.on_change { |text| block.call(text) }
      node
    end

    def checkbox(label : String = "", *, id : String? = nil, checked : Bool = false, disabled : Bool = false, **style) : Checkbox
      defaults = {foreground: theme.text, border: theme.text_muted, radius: theme.control_radius}
      disable(add(Checkbox.new(id || auto_id("checkbox"), label, **defaults.merge(style).merge({checked: checked, accent: theme.primary}))), disabled)
    end

    # A checkbox whose block receives the new checked state when toggled.
    def checkbox(label : String = "", *, id : String? = nil, checked : Bool = false, disabled : Bool = false, **style, &block : Bool -> _) : Checkbox
      node = checkbox(label, **style.merge({id: id, checked: checked, disabled: disabled}))
      node.on_change { |value| block.call(value) }
      node
    end

    def switch(label : String = "", *, id : String? = nil, checked : Bool = false, disabled : Bool = false, **style) : Switch
      defaults = {foreground: theme.text, border: theme.border, radius: theme.control_radius}
      disable(add(Switch.new(id || auto_id("switch"), label, **defaults.merge(style).merge({checked: checked, accent: theme.primary}))), disabled)
    end

    # A switch whose block receives the new checked state when toggled.
    def switch(label : String = "", *, id : String? = nil, checked : Bool = false, disabled : Bool = false, **style, &block : Bool -> _) : Switch
      node = switch(label, **style.merge({id: id, checked: checked, disabled: disabled}))
      node.on_change { |value| block.call(value) }
      node
    end

    def progress_bar(value : Float64, *, id : String? = nil, label : String = "", **style) : ProgressBar
      defaults = {background: theme.surface_hover}
      add(ProgressBar.new(id || auto_id("progress"), value, **defaults.merge(style).merge({label: label, accent: theme.primary})))
    end

    def scroll_view(
      *,
      id : String? = nil,
      label : String = "",
      scroll_x : Float64 = 0.0,
      scroll_y : Float64 = 0.0,
      **style,
      &
    ) : ScrollView
      defaults = {
        background:   theme.surface,
        foreground:   theme.text,
        border:       theme.border,
        border_width: 1.0,
      }
      options = defaults.merge(style).merge({label: label, scroll_x: scroll_x, scroll_y: scroll_y})
      node = ScrollView.new(id || auto_id("scroll"), **options)
      container(node) { with self yield }
    end

    # A flexible gap that absorbs free space along its parent's main axis.
    def spacer(*, id : String? = nil, **style) : Box
      defaults = {flex_grow: 1.0}
      add(Box.new(id || auto_id("spacer"), **defaults.merge(style)))
    end

    # A 1px rule in the theme's border color. Use `vertical: true` inside rows.
    def divider(*, id : String? = nil, vertical : Bool = false, **style) : Box
      node =
        if vertical
          Box.new(id || auto_id("divider"), **{width: 1.0, align_self: Align::Stretch, background: theme.border}.merge(style))
        else
          Box.new(id || auto_id("divider"), **{height: 1.0, align_self: Align::Stretch, background: theme.border}.merge(style))
        end
      add(node)
    end

    private def container(node : T, &) : T forall T
      add(node)
      @stack << node
      begin
        yield
      ensure
        @stack.pop
      end
      node
    end

    private def disable(node : T, disabled : Bool) : T forall T
      node.disabled = true if disabled
      node
    end

    private def add(node : T) : T forall T
      @stack.last.add(node)
      node
    end

    private def auto_id(prefix : String) : String
      @auto_id += 1
      "#{prefix}-#{@auto_id}"
    end
  end
end
