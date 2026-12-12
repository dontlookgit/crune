require "./events"
require "./spring"
require "./pixels"
require "./clipboard"
require "./desktop"
require "./node"
require "./layout"
require "./layout/yoga_layout"
require "./renderer"
require "./renderer/wgpu_renderer"
require "./window/glfw_window"
require "./theme"
require "./selector"

module Crune
  class NodeNotFoundError < Exception
    getter id : String

    def initialize(@id : String)
      super("no node with id #{@id.inspect}")
    end
  end

  class DuplicateNodeIdError < Exception
    getter id : String

    def initialize(@id : String)
      super("duplicate node id #{@id.inspect} in widget tree")
    end
  end

  class UnknownSpringError < Exception
    getter name : String

    def initialize(@name : String)
      super("no spring named #{@name.inspect}")
    end
  end

  # The application shell shared by headless and desktop modes.
  #
  # `App` owns the widget tree, viewport, pluggable layout engine, renderer,
  # central event queue, and animation clock. Headless calls never initialize
  # GLFW; `run_windowed` attaches the same tree and render pass to a live GLFW
  # surface and bridges OS input into the normal event queue.
  class App
    FRAME_SECONDS = 1.0 / 120.0

    getter root : Node
    getter viewport : Size
    getter events : EventQueue
    getter layout_engine : LayoutEngine
    getter renderer : Renderer
    getter time : Time::Span
    property title : String = "Crune"
    getter theme : Theme = Theme.dark
    # When true, the window close button hides the window instead of exiting.
    property keep_running_on_close : Bool = false

    @springs = Hash(String, Spring).new
    @index = Hash(String, Node).new
    @view : Proc(Theme, Node)?
    @dirty = false
    @frame_handlers = [] of Proc(Nil)
    @key_handlers = [] of Proc(KeyPress, Nil)
    @close_handlers = [] of Proc(Nil)
    @drop_handlers = [] of Proc(Array(String), Nil)
    @show_handlers = [] of Proc(Nil)
    @hide_handlers = [] of Proc(Nil)
    @reopen_handlers = [] of Proc(Nil)
    @hidden = false
    @window_hover_id : String?
    @window_pressed_id : String?
    @window_left_down = false
    @text_select_id : String?
    @text_select_anchor : Int32?
    @text_select_cursor : Int32?
    @focused_node_id : String?
    @clipboard_text : String = ""
    @clipboard_content : ClipboardContent = ClipboardContent.new
    @clipboard_window : GlfwWindow?
    @window : GlfwWindow?
    @window_icon : Pixels?
    @preferred_cursor : Cursor?
    @close_requested = false

    def initialize(
      @root : Node,
      width : Int32 = 640,
      height : Int32 = 480,
      @layout_engine : LayoutEngine = YogaLayoutEngine.new,
      @renderer : Renderer = WgpuRenderer.new,
      theme : Theme = Theme.dark,
    )
      @theme = theme
      raise ArgumentError.new("width must be at least 1") if width < 1
      raise ArgumentError.new("height must be at least 1") if height < 1

      @viewport = Size.new(width.to_f64, height.to_f64)
      @events = EventQueue.new
      @time = Time::Span.zero
      @window_hover_id = nil
      @window_pressed_id = nil
      @window_left_down = false
      @text_select_id = nil
      @text_select_anchor = nil
      @text_select_cursor = nil
      @focused_node_id = nil
      @clipboard_window = nil
      @window = nil
      @window_icon = nil
      @preferred_cursor = nil
      @close_requested = false
      validate_tree!
      layout!
    end

    def width : Int32
      @viewport.width.to_i
    end

    def height : Int32
      @viewport.height.to_i
    end

    # Update the layout viewport, typically from a GLFW resize callback.
    def resize_to(width : Int32, height : Int32) : Nil
      return if width < 1 || height < 1
      return if width == self.width && height == self.height

      @viewport = Size.new(width.to_f64, height.to_f64)
      layout!
    end

    # Deepest node under a framebuffer-space point. With `interactive_only`,
    # only buttons and nodes with click handlers participate. Nodes are visited
    # in paint order, so higher `z_index` siblings and overlays win.
    def hit_test(x : Float64, y : Float64, *, interactive_only : Bool = false) : Node?
      target = nil
      @root.each_node_paint_order do |node|
        next unless clip_contains?(node, x, y)
        if node.frame.contains?(x, y) && (!interactive_only || node.interactive?)
          target = node
        end
      end
      target
    end

    def node(id : String) : Node
      find_node(id) || raise NodeNotFoundError.new(id)
    end

    # Look up a node by id through the per-layout index, falling back to a tree
    # walk for nodes attached since the last layout pass.
    def find_node(id : String) : Node?
      if indexed = @index[id]?
        return indexed if attached?(indexed)
      end
      @root.find(id)
    end

    # All nodes matching a CSS-like `Selector`, in document order.
    def query(selector : String | Selector) : Array(Node)
      compiled = selector.is_a?(Selector) ? selector : Selector.new(selector)
      compiled.match_all(@root)
    end

    def query_one(selector : String | Selector) : Node?
      compiled = selector.is_a?(Selector) ? selector : Selector.new(selector)
      compiled.match_first(@root)
    end

    # The first node matching `selector`, raising when nothing matches.
    def find!(selector : String | Selector) : Node
      query_one(selector) || raise NodeNotFoundError.new(selector.to_s)
    end

    # True when this app was built with `Crune.view` and rebuilds its tree
    # from application state after input.
    def reactive? : Bool
      !@view.nil?
    end

    # Install a view builder. The current root should be its output; the next
    # invalidation rebuilds from it. `Crune.view` sets this up for you.
    def view=(builder : Proc(Theme, Node)) : Proc(Theme, Node)
      @view = builder
    end

    # Request a reactive rebuild on the next `tick`. Handlers dispatched by
    # Crune (clicks, keys, typing) invalidate automatically; call this after
    # changing state from a frame handler, timer, or background fiber.
    def invalidate! : Nil
      @dirty = true
    end

    def dirty? : Bool
      @dirty
    end

    # Rebuild the tree from the view builder now. Nodes whose id and class
    # match the previous tree keep their retained state: hover, focus, scroll
    # offsets, and text-input edits that the view did not override.
    def rebuild! : Nil
      builder = @view
      return unless builder

      @dirty = false
      fresh = builder.call(@theme)
      reconcile(@root, fresh)
      @root = fresh
      layout!
    end

    # Translate a GLFW key callback into a key press. Held keys auto-repeat so
    # Backspace, Delete, and arrow keys keep editing, but Enter and Space never
    # re-trigger button activation while held.
    def self.key_press_for(event : GlfwKeyEvent) : KeyPress?
      repeat = event.action == GlfwWindow::REPEAT
      return nil unless event.action == GlfwWindow::PRESS || repeat
      return nil unless key = GlfwWindow.key_name(event.key)
      return nil if repeat && key.in?("Enter", "Space")

      KeyPress.new(key, GlfwWindow.modifier_names(event.mods))
    end

    getter focused_node_id : String?

    # Register a global key handler. Handlers run before focused-node dispatch.
    def on_key(&handler : KeyPress -> _) : Nil
      @key_handlers << ->(event : KeyPress) {
        handler.call(event)
        nil
      }
    end

    # Enqueue a click. Events are drained by `tick` or `advance_time`, matching
    # a real input loop but without requiring one.
    def click(node_id : String) : Nil
      node(node_id)
      @events.enqueue(Click.new(node_id))
    end

    def hover(node_id : String) : Nil
      node(node_id)
      @events.enqueue(Hover.new(node_id))
    end

    def key_press(key : String, modifiers : Array(String) = [] of String, node_id : String? = nil) : Nil
      node(node_id) if node_id
      @events.enqueue(KeyPress.new(key, modifiers, node_id))
    end

    # Queue text insertion into a TextInput. The event is applied on tick.
    def type_text(node_id : String, text : String) : Nil
      target = node(node_id)
      unless target.role == "text_input"
        raise ArgumentError.new("node #{node_id.inspect} is not a text input")
      end
      @events.enqueue(TypeText.new(text, node_id))
    end

    # Queue a scroll offset change. Positive `dy` reveals content further down.
    def scroll(node_id : String, dy : Float64, dx : Float64 = 0.0) : Nil
      target = node(node_id)
      unless target.scrollable?
        raise ArgumentError.new("node #{node_id.inspect} is not scrollable")
      end
      @events.enqueue(Scroll.new(node_id, dx, dy))
    end

    def scroll(node_id : String, dy : Number, dx : Number = 0) : Nil
      scroll(node_id, dy.to_f64, dx.to_f64)
    end

    # Queue a pointer press on a node, showing its pressed style until
    # `release`. A full press-and-release is still reported with `click`.
    def press(node_id : String) : Nil
      node(node_id)
      @events.enqueue(Press.new(node_id))
    end

    def release : Nil
      @events.enqueue(Press.new)
    end

    # Feed a synthetic primary-button press in logical window pixels.
    def pointer_down(x : Float64, y : Float64) : Nil
      bridge_mouse_button(
        GlfwMouseButtonEvent.new(GlfwWindow::MOUSE_BUTTON_LEFT, GlfwWindow::PRESS, 0, x, y)
      )
    end

    # Move the synthetic pointer. While dragging a text input this extends the
    # selection.
    def pointer_move(x : Float64, y : Float64) : Nil
      bridge_pointer_move(x, y)
    end

    # Release the synthetic primary button. A matching press/release is queued
    # as a `Click`.
    def pointer_up(x : Float64, y : Float64) : Nil
      bridge_mouse_button(
        GlfwMouseButtonEvent.new(GlfwWindow::MOUSE_BUTTON_LEFT, GlfwWindow::RELEASE, 0, x, y)
      )
    end

    # Queue replacing a text input's whole value (and moving the caret to the
    # end). Applied on tick, like typing.
    def fill(node_id : String, text : String) : Nil
      target = node(node_id)
      unless target.role == "text_input"
        raise ArgumentError.new("node #{node_id.inspect} is not a text input")
      end
      @events.enqueue(ReplaceText.new(text, node_id))
    end

    # Read the text clipboard. Use `clipboard_content` for images and file lists.
    def clipboard : String
      read_clipboard
    end

    # Replace the clipboard with text. Use `clipboard_content=` for images/files.
    def clipboard=(text : String) : String
      self.clipboard_content = ClipboardContent.new(text: text)
      text
    end

    # Read the clipboard as text, image, and/or file list. Native image/file
    # formats use wl-clipboard/xclip on Linux; other platforms fall back to the
    # in-process headless clipboard.
    def clipboard_content : ClipboardContent
      if window = @clipboard_window
        text = window.clipboard_text
        files = Desktop.clipboard_files
        image = files ? nil : Desktop.clipboard_image
        content = ClipboardContent.new(
          text: text.empty? ? nil : text,
          image: image,
          files: files,
        )
        return content unless content.empty?
      end
      @clipboard_content
    end

    # Write text, image, or files. If multiple forms are present, files win,
    # then image, then text, because Linux clipboard owners expose one payload
    # at a time.
    def clipboard_content=(content : ClipboardContent) : ClipboardContent
      if window = @clipboard_window
        if files = content.files
          Desktop.write_clipboard_files(files)
        elsif image = content.image
          Desktop.write_clipboard_image(image)
        elsif text = content.text
          window.clipboard_text = text
        end
      end
      @clipboard_content = content
      @clipboard_text = content.text || ""
      content
    end

    def copy_image(pixels : Pixels) : Nil
      self.clipboard_content = ClipboardContent.image(pixels)
    end

    def copy_files(paths : Enumerable(String)) : Nil
      self.clipboard_content = ClipboardContent.files(paths)
    end

    def clipboard_image : Pixels?
      clipboard_content.image
    end

    def clipboard_files : Array(String)?
      clipboard_content.files
    end

    # Queue an IME composition update for a text input. Platform IME backends
    # call this while composing; the value is visible through `TextInput#preedit`.
    def ime_preedit(text : String, node_id : String? = nil) : Nil
      node(node_id) if node_id
      @events.enqueue(ImePreedit.new(text, node_id))
    end

    # Queue committing an IME composition string into the target (or focused)
    # text input.
    def ime_commit(text : String, node_id : String? = nil) : Nil
      node(node_id) if node_id
      @events.enqueue(ImeCommit.new(text, node_id))
    end

    # Immediately move accessibility focus. Normally clicking or a targeted key
    # event does this for you.
    def focus(node_id : String) : Nil
      target = node(node_id)
      previous = focused_node
      return if previous && previous.same?(target) && target.state.focused

      @root.each_node { |node| node.state.focused = false }
      previous.perform_blur if previous && !previous.same?(target)
      target.state.focused = true
      @focused_node_id = target.id
      target.perform_focus
    end

    # Drain events and advance animations by one deterministic frame.
    def tick(delta : Time::Span = 16.milliseconds) : Nil
      raise ArgumentError.new("tick duration must not be negative") if delta < Time::Span.zero

      process_events
      advance_springs(delta.total_seconds)
      @time += delta
      emit_frame
      finish_frame
    end

    # Fast-forward the deterministic clock without sleeping. Pending events are
    # processed first, then springs are integrated in fixed-size simulation
    # steps. Frame callbacks fire once at the final state.
    def advance_time(duration : Time::Span) : Nil
      raise ArgumentError.new("advance duration must not be negative") if duration < Time::Span.zero

      process_events
      remaining = duration.total_seconds
      while remaining > 0.0
        step = Math.min(remaining, FRAME_SECONDS)
        advance_springs(step)
        remaining -= step
      end
      @time += duration
      emit_frame
      finish_frame
    end

    # Register a named spring for app-driven animations. Reading it back via
    # `spring` returns a copy; use `set_spring_target` to retarget it.
    def register_spring(
      name : String,
      initial : Float64 = 0.0,
      target : Float64? = nil,
      stiffness : Float64 = Spring::DEFAULT_STIFFNESS,
      damping : Float64 = Spring::DEFAULT_DAMPING,
    ) : Spring
      initial_target = target.nil? ? initial : target.not_nil!
      spring = Spring.new(current: initial, target: initial_target, stiffness: stiffness, damping: damping)
      @springs[name] = spring
      spring
    end

    def spring(name : String) : Spring
      @springs[name]? || raise UnknownSpringError.new(name)
    end

    def spring?(name : String) : Spring?
      @springs[name]?
    end

    def spring_value(name : String) : Float64
      spring(name).current
    end

    def set_spring_target(name : String, target : Float64) : Nil
      current = spring(name)
      current.target = target
      @springs[name] = current
    end

    def spring_at_rest?(name : String) : Bool
      spring(name).at_rest?
    end

    def on_frame(&handler : -> _) : Nil
      @frame_handlers << -> {
        handler.call
        nil
      }
    end

    # Register a callback invoked when the window is closing (title-bar close or
    # `App#close`). All handlers run once before the loop returns.
    def on_close(&handler : -> _) : Nil
      @close_handlers << -> {
        handler.call
        nil
      }
    end

    # Register a callback for files dropped onto the window.
    def on_drop(&handler : Array(String) -> _) : Nil
      @drop_handlers << ->(paths : Array(String)) {
        handler.call(paths)
        nil
      }
    end

    # Register a callback for window show/hide/reopen transitions.
    def on_show(&handler : -> _) : Nil
      @show_handlers << -> {
        handler.call
        nil
      }
    end

    def on_hide(&handler : -> _) : Nil
      @hide_handlers << -> {
        handler.call
        nil
      }
    end

    # Called when a hidden window becomes visible again.
    def on_reopen(&handler : -> _) : Nil
      @reopen_handlers << -> {
        handler.call
        nil
      }
    end

    def hidden? : Bool
      @hidden
    end

    def visible? : Bool
      !@hidden
    end

    # Hide the desktop window. The loop keeps running so timers and tray/hotkey
    # work can continue; use `show` or `toggle_visibility` to restore it.
    def hide : Nil
      return if @hidden
      @hidden = true
      @window.try &.hide
      @hide_handlers.each &.call
    end

    # Restore and focus a hidden desktop window.
    def show : Nil
      return unless @hidden
      @hidden = false
      if window = @window
        window.show
        window.focus
      end
      @show_handlers.each &.call
      @reopen_handlers.each &.call
    end

    def toggle_visibility : Nil
      @hidden ? show : hide
    end

    # Ask a running windowed loop to exit at the next frame.
    def close : Nil
      @close_requested = true
    end

    getter window_icon : Pixels?

    # Set the window/taskbar icon. Applied immediately when a window is open.
    def window_icon=(pixels : Pixels?) : Pixels?
      @window_icon = pixels
      if window = @window
        window.window_icon = pixels if pixels
      end
      pixels
    end

    # Set the mouse cursor immediately and remember it for the next window.
    # The windowed loop otherwise derives it from the hovered node's
    # `style.cursor`.
    def cursor=(cursor : Cursor | Symbol | String) : Cursor
      parsed = Cursor.parse(cursor)
      @preferred_cursor = parsed
      if window = @window
        window.cursor = parsed
      else
        parsed
      end
    end

    # Assigning a theme remaps the standard tokens immediately.
    def theme=(theme : Theme) : Theme
      apply_theme(theme)
    end

    def layout! : Nil
      validate_tree!
      @layout_engine.layout(@root, @viewport)
      @root.each_node(&.post_layout)
      @root.each_node(&.late_post_layout)
      @root.apply_clip
    end

    # Remap standard theme token colors across the current tree. Custom colors
    # that are not one of the previous theme's tokens are preserved.
    def apply_theme(theme : Theme) : Theme
      if reactive?
        # Reactive views read theme tokens directly; rebuild instead of
        # remapping colors.
        @theme = theme
        rebuild!
        return theme
      end

      previous = @theme
      @root.each_node do |node|
        style = node.style
        style.background = remap_theme_color(style.background, previous, theme)
        style.foreground = remap_theme_color(style.foreground, previous, theme) || style.foreground
        style.border_color = remap_theme_color(style.border_color, previous, theme)
        node.theme_changed(previous, theme)
      end
      @theme = theme
    end

    def render : Frame
      layout!
      @renderer.render(@root, @viewport)
    end

    def screenshot(path : String) : Frame
      frame = render
      frame.save_png(path)
      frame
    end

    # Create a GLFW window and run the real-time desktop loop.
    #
    # The renderer must be a `WgpuRenderer`; software rendering remains the
    # headless fallback. Width/height default to the app's current viewport.
    def run_windowed(
      title : String? = nil,
      width : Int32? = nil,
      height : Int32? = nil,
      *,
      target_fps : Int32 = 60,
    ) : Nil
      window = GlfwWindow.new(title || @title, width || self.width, height || self.height)
      begin
        run_windowed(window, target_fps: target_fps)
      ensure
        window.close
      end
    end

    # Run an existing desktop window. The caller keeps ownership and should
    # close it after this method returns.
    def run_windowed(window : GlfwWindow, *, target_fps : Int32 = 60) : Nil
      raise ArgumentError.new("target_fps must be positive") if target_fps < 1

      gpu = @renderer.as?(WgpuRenderer)
      unless gpu
        raise ArgumentError.new("windowed mode requires Crune::WgpuRenderer; use --headless with SoftwareRenderer")
      end

      @window = window
      @clipboard_window = window
      @close_requested = false
      window.window_icon = @window_icon.not_nil! if @window_icon
      window.cursor = @preferred_cursor.not_nil! if @preferred_cursor
      window.hide if @hidden
      window.on_close = -> {
        if keep_running_on_close
          hide
          window.should_close = false
        else
          @close_requested = true
        end
        nil
      }
      window.on_drop = ->(paths : Array(String)) {
        @events.enqueue(Drop.new(paths))
        nil
      }
      logical_width = window.window_width
      logical_height = window.window_height
      resize_to(logical_width, logical_height)
      gpu.attach_window(window)

      window.on_resize = ->(width : Int32, height : Int32) {
        window.refresh_sizes
        if width > 0 && height > 0
          resize_to(window.window_width, window.window_height)
          gpu.resize_surface(width, height, window.content_scale)
        end
        nil
      }
      window.on_cursor_pos = ->(x : Float64, y : Float64) {
        bridge_pointer_move(x, y)
        nil
      }
      window.on_mouse_button = ->(event : GlfwMouseButtonEvent) {
        bridge_mouse_button(event)
        nil
      }
      window.on_key = ->(event : GlfwKeyEvent) {
        bridge_key(event)
        nil
      }
      window.on_char = ->(text : String) {
        bridge_char(text)
        nil
      }
      window.on_scroll = ->(x_offset : Float64, y_offset : Float64) {
        bridge_scroll(window, x_offset, y_offset)
        nil
      }

      cursor_x, cursor_y = window.cursor_position
      bridge_pointer_move(cursor_x, cursor_y)

      frame_seconds = 1.0 / target_fps
      max_frames = ENV["CRUNE_WINDOW_FRAMES"]?.try(&.to_i?)
      frame_index = 0
      last_frame = monotonic_now

      until window.should_close? || @close_requested
        break if max_frames && frame_index >= max_frames

        window.poll_events
        window.refresh_sizes
        frame_width, frame_height = window.framebuffer_size
        if frame_width > 0 && frame_height > 0
          gpu.resize_surface(frame_width, frame_height, window.content_scale)
        end
        if window.window_width > 0 && window.window_height > 0 &&
           (window.window_width != self.width || window.window_height != self.height)
          resize_to(window.window_width, window.window_height)
        end

        now = monotonic_now
        delta = now - last_frame
        last_frame = now

        tick(delta)
        gpu.render_to_surface(@root, @viewport) unless @hidden
        frame_index += 1

        elapsed = (monotonic_now - now).total_seconds
        idle = frame_seconds - elapsed
        sleep(idle.seconds) if idle > 0.0
      end

      @close_handlers.each &.call if window.should_close? || @close_requested
    ensure
      window.on_resize = nil
      window.on_cursor_pos = nil
      window.on_mouse_button = nil
      window.on_key = nil
      window.on_char = nil
      window.on_scroll = nil
      window.on_close = nil
      window.on_drop = nil
      @window_hover_id = nil
      @window_pressed_id = nil
      @window_left_down = false
      @text_select_id = nil
      @text_select_anchor = nil
      @text_select_cursor = nil
      apply_hover(nil)
      apply_press(nil)
      clear_focus
      @window = nil
      @clipboard_window = nil
      @renderer.as?(WgpuRenderer).try &.detach_surface
    end

    def tree_snapshot : TreeSnapshot
      layout!
      TreeSnapshot.from(@root, @viewport.width, @viewport.height)
    end

    def dump_tree(path : String) : TreeSnapshot
      snapshot = tree_snapshot
      directory = File.dirname(path)
      Dir.mkdir_p(directory) unless directory.empty? || Dir.exists?(directory)
      File.write(path, snapshot.to_pretty_json + "\n")
      snapshot
    end

    # `Time.instant` replaced `Time.monotonic` in Crystal 1.19; keep the
    # documented 1.18 floor without triggering deprecation warnings on 1.22+.
    private def monotonic_now
      {% if compare_versions(Crystal::VERSION, "1.19.0") >= 0 %}
        Time.instant
      {% else %}
        Time.monotonic
      {% end %}
    end

    private def bridge_pointer_move(x : Float64, y : Float64) : Nil
      update_cursor(x, y)
      continue_text_selection(x, y) if @window_left_down
      target = hit_test(x, y, interactive_only: true)
      target_id = target.try(&.id)
      return if target_id == @window_hover_id

      @window_hover_id = target_id
      @events.enqueue(Hover.new(target_id))
    end

    private def start_text_selection(x : Float64, y : Float64) : Nil
      target = hit_test(x, y)
      unless target && target.role == "text_input" && !target.effectively_disabled?
        @text_select_id = nil
        @text_select_anchor = nil
        @text_select_cursor = nil
        return
      end

      index = target.index_at(x, y)
      @text_select_id = target.id
      @text_select_anchor = index
      @text_select_cursor = index
      @events.enqueue(SelectText.new(target.id, index, index))
    end

    private def continue_text_selection(x : Float64, y : Float64) : Nil
      return unless id = @text_select_id
      return unless anchor = @text_select_anchor
      target = find_node(id)
      return unless target

      index = target.index_at(x, y)
      return if index == @text_select_cursor
      @text_select_cursor = index
      @events.enqueue(SelectText.new(id, anchor, index))
    end

    # Cursor reflects the topmost node under the pointer (interactive or not).
    private def update_cursor(x : Float64, y : Float64) : Nil
      window = @window
      return unless window
      target = hit_test(x, y)
      window.cursor = target.try(&.effective_cursor) || Cursor::Default
    end

    private def bridge_mouse_button(event : GlfwMouseButtonEvent) : Nil
      bridge_pointer_move(event.x, event.y)
      return unless event.button == GlfwWindow::MOUSE_BUTTON_LEFT

      case event.action
      when GlfwWindow::PRESS
        @window_left_down = true
        pressed_id = hit_test(event.x, event.y, interactive_only: true).try(&.id)
        @window_pressed_id = pressed_id
        @events.enqueue(Press.new(pressed_id)) if pressed_id
        start_text_selection(event.x, event.y)
      when GlfwWindow::RELEASE
        @window_left_down = false
        @text_select_id = nil
        @text_select_anchor = nil
        @text_select_cursor = nil
        pressed_id = @window_pressed_id
        @window_pressed_id = nil
        @events.enqueue(Press.new) if pressed_id
        release_target = hit_test(event.x, event.y, interactive_only: true)
        if pressed_id && release_target && release_target.id == pressed_id
          @events.enqueue(Click.new(pressed_id))
        end
      end
    end

    private def bridge_key(event : GlfwKeyEvent) : Nil
      if key_press = App.key_press_for(event)
        @events.enqueue(key_press)
      end
    end

    private def remap_theme_color(color : Color?, old_theme : Theme, new_theme : Theme) : Color?
      return nil unless color
      return new_theme.background if color == old_theme.background
      return new_theme.surface if color == old_theme.surface
      return new_theme.surface_hover if color == old_theme.surface_hover
      return new_theme.border if color == old_theme.border
      return new_theme.primary if color == old_theme.primary
      return new_theme.text if color == old_theme.text
      return new_theme.text_muted if color == old_theme.text_muted
      color
    end

    private def clip_contains?(node : Node, x : Float64, y : Float64) : Bool
      clip = node.clip
      clip.nil? || clip.contains?(x, y)
    end

    # Rebuild the id index, rejecting duplicate ids, and drop focus that
    # points at a node no longer in the tree.
    private def validate_tree! : Nil
      index = Hash(String, Node).new
      @root.each_node do |node|
        raise DuplicateNodeIdError.new(node.id) if index.has_key?(node.id)
        index[node.id] = node
      end
      @index = index
      if id = @focused_node_id
        target = index[id]?
        if target.nil? || !target.visible_in_tree? || target.effectively_disabled?
          previous = focused_node
          @root.each_node { |node| node.state.focused = false }
          @focused_node_id = nil
          previous.try &.perform_blur
        end
      end
    end

    private def attached?(node : Node) : Bool
      current = node
      while parent = current.parent
        current = parent
      end
      current.same?(@root)
    end

    private def finish_frame : Nil
      rebuild! if @dirty && reactive?
      advance_node_time
      layout!
    end

    private def reconcile(previous : Node, fresh : Node) : Nil
      old_nodes = Hash(String, Node).new
      previous.each_node { |node| old_nodes[node.id] = node }
      fresh.each_node do |node|
        if old = old_nodes[node.id]?
          node.adopt_retained_state(old) if old.class == node.class
        end
      end
    end

    # Apply queued input. Events whose target vanished since they were queued
    # (e.g. removed by a reactive rebuild) or became disabled are dropped.
    private def process_events : Nil
      while event = @events.dequeue
        target_id = event.node_id
        target = target_id.try { |id| find_node(id) }
        next if target_id && target.nil?

        case event
        when Click
          if target && !target.effectively_disabled?
            activate(target)
            @dirty = true
          end
        when Hover
          apply_hover(target)
        when Press
          apply_press(target.try { |node| node.effectively_disabled? ? nil : node })
        when KeyPress
          dispatch_key(event)
          @dirty = true
        when Scroll
          target.try { |node| node.scroll_by(event.dx, event.dy) if node.scrollable? }
        when TypeText
          dispatch_type_text(event)
          @dirty = true
        when ReplaceText
          if target && !target.effectively_disabled?
            focus(target.id) unless target.focused?
            target.replace_text(event.text)
            @dirty = true
          end
        when ImePreedit
          input = target || focused_node
          if input && input.visible_in_tree? && !input.effectively_disabled?
            focus(input.id) unless input.focused?
            input.preedit = event.text
            @dirty = true
          end
        when ImeCommit
          input = target || focused_node
          if input && input.visible_in_tree? && !input.effectively_disabled?
            focus(input.id) unless input.focused?
            input.commit_preedit(event.text)
            @dirty = true
          end
        when Drop
          @drop_handlers.each &.call(event.paths)
        when SelectText
          if target && target.visible_in_tree? && !target.effectively_disabled?
            focus(target.id) unless target.focused?
            target.select_range(event.anchor, event.cursor)
            @dirty = true
          end
        else
          raise "unsupported event #{event.class}"
        end
      end
    end

    private def dispatch_key(event : KeyPress) : Nil
      @key_handlers.each &.call(event)

      if event.key.downcase == "tab"
        cycle_focus(backward: modifier_pressed?(event, "shift"))
        return
      end

      target =
        if node_id = event.node_id
          find_node(node_id)
        else
          focused_node
        end
      return unless target
      return unless target.visible_in_tree?
      return if target.effectively_disabled?

      if target.role == "text_input" && handle_clipboard_shortcut(target, event)
        return
      end

      target.perform_key(event)
      activate(target) if target.activatable? && activation_key?(event.key)
    end

    private def dispatch_type_text(event : TypeText) : Nil
      target = event.node_id.try { |id| find_node(id) } || focused_node
      return unless target
      return unless target.role == "text_input"
      return unless target.visible_in_tree?
      return if target.effectively_disabled?

      focus(target.id) unless target.focused?
      target.insert_text(event.text)
    end

    private def handle_clipboard_shortcut(target : Node, event : KeyPress) : Bool
      return false unless modifier_pressed?(event, "control", "super", "command", "cmd", "meta")

      case event.key.downcase
      when "c"
        write_clipboard(target.selected_text || target.copyable_text || "")
        true
      when "x"
        if text = target.selected_text
          write_clipboard(text)
          target.delete_selection
          @dirty = true
        end
        true
      when "v"
        target.insert_text(read_clipboard)
        @dirty = true
        true
      when "a"
        target.select_all
        @dirty = true
        true
      when "z"
        if modifier_pressed?(event, "shift")
          target.redo
        else
          target.undo
        end
        @dirty = true
        true
      when "y"
        target.redo
        @dirty = true
        true
      else
        false
      end
    end

    private def modifier_pressed?(event : KeyPress, *names : String) : Bool
      event.modifiers.any? { |modifier| names.includes?(modifier.downcase) }
    end

    private def read_clipboard : String
      if window = @clipboard_window
        window.clipboard_text
      else
        @clipboard_text
      end
    end

    private def write_clipboard(text : String) : Nil
      if window = @clipboard_window
        window.clipboard_text = text
      else
        @clipboard_text = text
      end
    end

    private def bridge_char(text : String) : Nil
      return if text.empty?
      return unless focused = focused_node
      return unless focused.role == "text_input"
      @events.enqueue(TypeText.new(text, focused.id))
    end

    private def bridge_scroll(window : GlfwWindow, x_offset : Float64, y_offset : Float64) : Nil
      x, y = window.cursor_position
      target = scroll_target_at(x, y)
      return unless target

      @events.enqueue(Scroll.new(target.id, -x_offset * 40.0, -y_offset * 40.0))
    end

    private def scroll_target_at(x : Float64, y : Float64) : Node?
      target = nil
      @root.each_node_paint_order do |node|
        if node.scrollable? && clip_contains?(node, x, y) && node.frame.contains?(x, y)
          target = node
        end
      end
      target
    end

    private def cycle_focus(*, backward : Bool = false) : Nil
      candidates = [] of Node
      @root.each_node { |node| candidates << node if node.focusable? }
      return if candidates.empty?

      current = focused_node
      index = current ? candidates.index { |node| node.same?(current) } : nil
      if index.nil?
        focus(candidates[backward ? -1 : 0].id)
      else
        delta = backward ? -1 : 1
        focus(candidates[(index + delta) % candidates.size].id)
      end
    end

    private def activation_key?(key : String) : Bool
      key.downcase.in?("enter", "return", " ", "space", "spacebar")
    end

    private def activate(target : Node) : Nil
      focus(target.id)
      target.state.pressed = true
      begin
        target.perform_click
      ensure
        target.state.pressed = false
      end
    end

    private def apply_hover(target : Node?) : Nil
      @root.each_node { |node| node.state.hovered = false }
      target.try { |node| node.state.hovered = true }
    end

    private def apply_press(target : Node?) : Nil
      @root.each_node { |node| node.state.pressed = false }
      target.try { |node| node.state.pressed = true }
    end

    private def clear_focus : Nil
      previous = focused_node
      @root.each_node { |node| node.state.focused = false }
      @focused_node_id = nil
      previous.try &.perform_blur
    end

    private def focused_node : Node?
      if id = @focused_node_id
        target = @root.find(id)
        return target if target
      end
      @root.each_node do |node|
        return node if node.state.focused
      end
      nil
    end

    private def advance_node_time : Nil
      @root.each_node { |node| node.advance_time(@time) }
    end

    private def advance_springs(seconds : Float64) : Nil
      return if seconds <= 0.0
      @springs.each do |name, spring|
        spring.advance(seconds)
        @springs[name] = spring
      end
    end

    private def emit_frame : Nil
      @frame_handlers.each &.call
    end
  end
end
