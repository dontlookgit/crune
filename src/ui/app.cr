require "./events"
require "./spring"
require "./node"
require "./layout"
require "./layout/yoga_layout"
require "./renderer"
require "./renderer/wgpu_renderer"
require "./window/glfw_window"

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

    @springs = Hash(String, Spring).new
    @frame_handlers = [] of Proc(Nil)
    @window_hover_id : String?
    @window_pressed_id : String?

    def initialize(
      @root : Node,
      width : Int32 = 640,
      height : Int32 = 480,
      @layout_engine : LayoutEngine = YogaLayoutEngine.new,
      @renderer : Renderer = WgpuRenderer.new,
    )
      raise ArgumentError.new("width must be at least 1") if width < 1
      raise ArgumentError.new("height must be at least 1") if height < 1

      @viewport = Size.new(width.to_f64, height.to_f64)
      @events = EventQueue.new
      @time = Time::Span.zero
      @window_hover_id = nil
      @window_pressed_id = nil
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
    # only buttons and nodes with click handlers participate.
    def hit_test(x : Float64, y : Float64, *, interactive_only : Bool = false) : Node?
      target = nil
      @root.each_node do |node|
        if node.frame.contains?(x, y) && (!interactive_only || node.interactive?)
          target = node
        end
      end
      target
    end

    def node(id : String) : Node
      @root.find(id) || raise NodeNotFoundError.new(id)
    end

    def find_node(id : String) : Node?
      @root.find(id)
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

    # Immediately move accessibility focus. Normally clicking or a targeted key
    # event does this for you.
    def focus(node_id : String) : Nil
      target = node(node_id)
      clear_focus
      target.state.focused = true
    end

    # Drain events and advance animations by one deterministic frame.
    def tick(delta : Time::Span = 16.milliseconds) : Nil
      raise ArgumentError.new("tick duration must not be negative") if delta < Time::Span.zero

      process_events
      advance_springs(delta.total_seconds)
      @time += delta
      emit_frame
      layout!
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
      layout!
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

    def layout! : Nil
      @layout_engine.layout(@root, @viewport)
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
      title : String = "Crune",
      width : Int32? = nil,
      height : Int32? = nil,
      *,
      target_fps : Int32 = 60,
    ) : Nil
      window = GlfwWindow.new(title, width || self.width, height || self.height)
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

      initial_width, initial_height = window.framebuffer_size
      resize_to(initial_width, initial_height)
      gpu.attach_window(window)

      window.on_resize = ->(width : Int32, height : Int32) {
        if width > 0 && height > 0
          resize_to(width, height)
          gpu.resize_surface(width, height)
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

      cursor_x, cursor_y = window.cursor_position
      bridge_pointer_move(cursor_x, cursor_y)

      frame_seconds = 1.0 / target_fps
      max_frames = ENV["CRUNE_WINDOW_FRAMES"]?.try(&.to_i?)
      frame_index = 0
      last_frame = Time.monotonic

      until window.should_close?
        break if max_frames && frame_index >= max_frames

        window.poll_events
        window.refresh_sizes
        frame_width, frame_height = window.framebuffer_size
        if frame_width > 0 && frame_height > 0 &&
           (frame_width != self.width || frame_height != self.height)
          resize_to(frame_width, frame_height)
          gpu.resize_surface(frame_width, frame_height)
        end

        now = Time.monotonic
        delta = now - last_frame
        last_frame = now

        tick(delta)
        gpu.render_to_surface(@root, @viewport)
        frame_index += 1

        elapsed = (Time.monotonic - now).total_seconds
        idle = frame_seconds - elapsed
        sleep(idle.seconds) if idle > 0.0
      end
    ensure
      window.on_resize = nil
      window.on_cursor_pos = nil
      window.on_mouse_button = nil
      window.on_key = nil
      @window_hover_id = nil
      @window_pressed_id = nil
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

    private def bridge_pointer_move(x : Float64, y : Float64) : Nil
      target = hit_test(x, y, interactive_only: true)
      target_id = target.try(&.id)
      return if target_id == @window_hover_id

      @window_hover_id = target_id
      @events.enqueue(Hover.new(target_id))
    end

    private def bridge_mouse_button(event : GlfwMouseButtonEvent) : Nil
      bridge_pointer_move(event.x, event.y)
      return unless event.button == GlfwWindow::MOUSE_BUTTON_LEFT

      case event.action
      when GlfwWindow::PRESS
        @window_pressed_id = hit_test(event.x, event.y, interactive_only: true).try(&.id)
      when GlfwWindow::RELEASE
        pressed_id = @window_pressed_id
        @window_pressed_id = nil
        release_target = hit_test(event.x, event.y, interactive_only: true)
        if pressed_id && release_target && release_target.id == pressed_id
          @events.enqueue(Click.new(pressed_id))
        end
      end
    end

    private def bridge_key(event : GlfwKeyEvent) : Nil
      return unless event.action == GlfwWindow::PRESS
      return unless key = GlfwWindow.key_name(event.key)

      @events.enqueue(KeyPress.new(key, GlfwWindow.modifier_names(event.mods)))
    end

    private def validate_tree! : Nil
      ids = Set(String).new
      @root.each_node do |node|
        raise DuplicateNodeIdError.new(node.id) if ids.includes?(node.id)
        ids << node.id
      end
    end

    private def process_events : Nil
      while event = @events.dequeue
        case event
        when Click
          activate(node(event.node_id.not_nil!))
        when Hover
          apply_hover(event.node_id.try { |id| node(id) })
        when KeyPress
          dispatch_key(event)
        else
          raise "unsupported event #{event.class}"
        end
      end
    end

    private def dispatch_key(event : KeyPress) : Nil
      target =
        if node_id = event.node_id
          node(node_id)
        else
          focused_node
        end
      return unless target

      target.perform_key(event)
      activate(target) if target.role == "button" && activation_key?(event.key)
    end

    private def activation_key?(key : String) : Bool
      key.downcase.in?("enter", "return", " ", "space", "spacebar")
    end

    private def activate(target : Node) : Nil
      clear_focus
      target.state.focused = true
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

    private def clear_focus : Nil
      @root.each_node { |node| node.state.focused = false }
    end

    private def focused_node : Node?
      @root.each_node do |node|
        return node if node.state.focused
      end
      nil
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
