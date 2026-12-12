# Lightweight GLFW bindings and the desktop window used by Crune.
#
# GLFW is always initialized with `GLFW_CLIENT_API = GLFW_NO_API`: wgpu owns
# the presentation surface, so GLFW must not create an OpenGL context.

require "../pixels"

{% if flag?(:darwin) %}
  @[Link(ldflags: "-L/opt/homebrew/lib -L/usr/local/lib -lglfw -Wl,-rpath,/opt/homebrew/lib -Wl,-rpath,/usr/local/lib -framework Cocoa -framework QuartzCore -framework Metal -lobjc")]
{% elsif flag?(:win32) %}
  @[Link("glfw3")]
{% else %}
  @[Link("glfw")]
{% end %}
lib LibGLFW
  alias Window = Void*
  alias Monitor = Void*
  alias Cursor = Void*

  struct Image
    width : Int32
    height : Int32
    pixels : UInt8*
  end

  CLIENT_API = 0x00022001
  NO_API     =          0
  RESIZABLE  = 0x00020003

  PRESS   = 1
  RELEASE = 0
  REPEAT  = 2

  MOUSE_BUTTON_LEFT = 0

  CURSOR_ARROW       = 0x00036001
  CURSOR_IBEAM       = 0x00036002
  CURSOR_CROSSHAIR   = 0x00036003
  CURSOR_HAND        = 0x00036004
  CURSOR_HRESIZE     = 0x00036005
  CURSOR_VRESIZE     = 0x00036006
  CURSOR_NOT_ALLOWED = 0x00036007

  MOD_SHIFT   = 0x0001
  MOD_CONTROL = 0x0002
  MOD_ALT     = 0x0004
  MOD_SUPER   = 0x0008

  KEY_SPACE     =  32
  KEY_ESCAPE    = 256
  KEY_ENTER     = 257
  KEY_TAB       = 258
  KEY_BACKSPACE = 259
  KEY_INSERT    = 260
  KEY_DELETE    = 261
  KEY_RIGHT     = 262
  KEY_LEFT      = 263
  KEY_DOWN      = 264
  KEY_UP        = 265
  KEY_HOME      = 268
  KEY_END       = 269
  KEY_PAGE_UP   = 266
  KEY_PAGE_DOWN = 267

  PLATFORM         = 0x00050003
  PLATFORM_WIN32   = 0x00060001
  PLATFORM_COCOA   = 0x00060002
  PLATFORM_WAYLAND = 0x00060003
  PLATFORM_X11     = 0x00060004

  WINDOW_ATTRIB_VISIBLE = 0x00020004

  alias FramebufferSizeCallback = (Window, Int32, Int32) -> Void
  alias CursorPosCallback = (Window, Float64, Float64) -> Void
  alias MouseButtonCallback = (Window, Int32, Int32, Int32) -> Void
  alias KeyCallback = (Window, Int32, Int32, Int32, Int32) -> Void
  alias CharCallback = (Window, UInt32) -> Void
  alias ScrollCallback = (Window, Float64, Float64) -> Void
  alias CloseCallback = (Window) -> Void
  alias DropCallback = (Window, Int32, UInt8**) -> Void

  fun init = glfwInit : Int32
  fun init_hint = glfwInitHint(hint : Int32, value : Int32) : Void
  fun terminate = glfwTerminate : Void
  fun get_error = glfwGetError(description : Pointer(Pointer(LibC::Char))) : Int32

  fun window_hint = glfwWindowHint(hint : Int32, value : Int32) : Void
  fun create_window = glfwCreateWindow(width : Int32, height : Int32, title : LibC::Char*, monitor : Monitor, share : Window) : Window
  fun destroy_window = glfwDestroyWindow(window : Window) : Void
  fun window_should_close = glfwWindowShouldClose(window : Window) : Int32
  fun poll_events = glfwPollEvents : Void
  fun get_framebuffer_size = glfwGetFramebufferSize(window : Window, width : Int32*, height : Int32*) : Void
  fun get_window_size = glfwGetWindowSize(window : Window, width : Int32*, height : Int32*) : Void
  fun get_cursor_pos = glfwGetCursorPos(window : Window, xpos : Float64*, ypos : Float64*) : Void
  fun set_window_size_limits = glfwSetWindowSizeLimits(window : Window, min_width : Int32, min_height : Int32, max_width : Int32, max_height : Int32) : Void
  fun show_window = glfwShowWindow(window : Window) : Void
  fun hide_window = glfwHideWindow(window : Window) : Void
  fun focus_window = glfwFocusWindow(window : Window) : Void
  fun get_window_attrib = glfwGetWindowAttrib(window : Window, attrib : Int32) : Int32
  fun set_window_should_close = glfwSetWindowShouldClose(window : Window, value : Int32) : Void

  fun set_framebuffer_size_callback = glfwSetFramebufferSizeCallback(window : Window, callback : FramebufferSizeCallback) : Void*
  fun set_cursor_pos_callback = glfwSetCursorPosCallback(window : Window, callback : CursorPosCallback) : Void*
  fun set_mouse_button_callback = glfwSetMouseButtonCallback(window : Window, callback : MouseButtonCallback) : Void*
  fun set_key_callback = glfwSetKeyCallback(window : Window, callback : KeyCallback) : Void*
  fun set_char_callback = glfwSetCharCallback(window : Window, callback : CharCallback) : Void*
  fun set_scroll_callback = glfwSetScrollCallback(window : Window, callback : ScrollCallback) : Void*
  fun set_window_close_callback = glfwSetWindowCloseCallback(window : Window, callback : CloseCallback) : Void*
  fun set_drop_callback = glfwSetDropCallback(window : Window, callback : DropCallback) : Void*
  fun set_window_icon = glfwSetWindowIcon(window : Window, count : Int32, images : Image*) : Void
  fun create_standard_cursor = glfwCreateStandardCursor(shape : Int32) : Cursor
  fun destroy_cursor = glfwDestroyCursor(cursor : Cursor) : Void
  fun set_cursor = glfwSetCursor(window : Window, cursor : Cursor) : Void
  fun get_clipboard_string = glfwGetClipboardString(window : Window) : LibC::Char*
  fun set_clipboard_string = glfwSetClipboardString(window : Window, text : LibC::Char*) : Void

  {% if flag?(:darwin) %}
    fun get_cocoa_window = glfwGetCocoaWindow(window : Window) : Void*
  {% elsif flag?(:win32) %}
    fun get_win32_window = glfwGetWin32Window(window : Window) : Void*
  {% else %}
    fun get_wayland_display = glfwGetWaylandDisplay : Void*
    fun get_wayland_window = glfwGetWaylandWindow(window : Window) : Void*
    fun get_x11_display = glfwGetX11Display : Void*
    fun get_x11_window = glfwGetX11Window(window : Window) : LibC::ULong
  {% end %}
end

module Crune
  class GlfwError < Exception
  end

  record GlfwMouseButtonEvent,
    button : Int32,
    action : Int32,
    mods : Int32,
    x : Float64,
    y : Float64

  record GlfwKeyEvent,
    key : Int32,
    scancode : Int32,
    action : Int32,
    mods : Int32

  # A single GLFW window plus platform-native handle access.
  #
  # Callback properties receive logical window coordinates, matching the Yoga
  # layout viewport. `content_scale` maps those to physical framebuffer pixels
  # for HiDPI rendering. The App layer turns callbacks into the normal
  # `Hover`/`Click`/`KeyPress`/`Scroll` queue.
  class GlfwWindow
    PRESS   = LibGLFW::PRESS
    RELEASE = LibGLFW::RELEASE
    REPEAT  = LibGLFW::REPEAT

    MOUSE_BUTTON_LEFT = LibGLFW::MOUSE_BUTTON_LEFT

    CURSOR_POS_CALLBACK = ->(native : LibGLFW::Window, x : Float64, y : Float64) do
      GlfwWindow.dispatch_cursor_pos(native, x, y)
    end

    MOUSE_BUTTON_CALLBACK = ->(native : LibGLFW::Window, button : Int32, action : Int32, mods : Int32) do
      GlfwWindow.dispatch_mouse_button(native, button, action, mods)
    end

    KEY_CALLBACK = ->(native : LibGLFW::Window, key : Int32, scancode : Int32, action : Int32, mods : Int32) do
      GlfwWindow.dispatch_key(native, key, scancode, action, mods)
    end

    FRAMEBUFFER_SIZE_CALLBACK = ->(native : LibGLFW::Window, width : Int32, height : Int32) do
      GlfwWindow.dispatch_framebuffer_size(native, width, height)
    end

    CHAR_CALLBACK = ->(native : LibGLFW::Window, codepoint : UInt32) do
      GlfwWindow.dispatch_char(native, codepoint)
    end

    SCROLL_CALLBACK = ->(native : LibGLFW::Window, x_offset : Float64, y_offset : Float64) do
      GlfwWindow.dispatch_scroll(native, x_offset, y_offset)
    end

    CLOSE_CALLBACK = ->(native : LibGLFW::Window) do
      GlfwWindow.dispatch_close(native)
    end

    DROP_CALLBACK = ->(native : LibGLFW::Window, count : Int32, paths : UInt8**) do
      GlfwWindow.dispatch_drop(native, count, paths)
    end

    @@window_count = 0
    @@registry = {} of UInt64 => GlfwWindow

    getter title : String
    getter handle : LibGLFW::Window
    getter framebuffer_width : Int32
    getter framebuffer_height : Int32
    getter window_width : Int32
    getter window_height : Int32
    getter? closed : Bool

    property on_cursor_pos : Proc(Float64, Float64, Nil)?
    property on_mouse_button : Proc(GlfwMouseButtonEvent, Nil)?
    property on_key : Proc(GlfwKeyEvent, Nil)?
    property on_char : Proc(String, Nil)?
    property on_scroll : Proc(Float64, Float64, Nil)?
    property on_resize : Proc(Int32, Int32, Nil)?
    property on_close : Proc(Nil)?
    property on_drop : Proc(Array(String), Nil)?

    @cursors : Hash(Cursor, LibGLFW::Cursor)

    def initialize(@title : String, width : Int32, height : Int32, resizable : Bool = true)
      raise ArgumentError.new("window width and height must be positive") if width < 1 || height < 1

      @closed = false
      @handle = Pointer(Void).null
      @framebuffer_width = width
      @framebuffer_height = height
      @window_width = width
      @window_height = height
      @cursor_x = 0.0
      @cursor_y = 0.0
      @on_cursor_pos = nil
      @on_mouse_button = nil
      @on_key = nil
      @on_char = nil
      @on_scroll = nil
      @on_resize = nil
      @on_close = nil
      @on_drop = nil
      @cursors = Hash(Cursor, LibGLFW::Cursor).new
      @current_cursor = Cursor::Default

      self.class.acquire_initialization
      LibGLFW.window_hint(LibGLFW::CLIENT_API, LibGLFW::NO_API)
      LibGLFW.window_hint(LibGLFW::RESIZABLE, resizable ? 1 : 0)

      native = LibGLFW.create_window(width, height, @title.to_unsafe, Pointer(Void).null, Pointer(Void).null)
      if native.null?
        self.class.release_initialization
        raise_glfw_error("failed to create GLFW window")
      end
      @handle = native

      @@registry[@handle.address] = self
      LibGLFW.set_framebuffer_size_callback(@handle, FRAMEBUFFER_SIZE_CALLBACK)
      LibGLFW.set_cursor_pos_callback(@handle, CURSOR_POS_CALLBACK)
      LibGLFW.set_mouse_button_callback(@handle, MOUSE_BUTTON_CALLBACK)
      LibGLFW.set_key_callback(@handle, KEY_CALLBACK)
      LibGLFW.set_char_callback(@handle, CHAR_CALLBACK)
      LibGLFW.set_scroll_callback(@handle, SCROLL_CALLBACK)
      LibGLFW.set_window_close_callback(@handle, CLOSE_CALLBACK)
      LibGLFW.set_drop_callback(@handle, DROP_CALLBACK)
      LibGLFW.set_window_size_limits(@handle, 1, 1, Int32::MAX, Int32::MAX)

      refresh_sizes
      @cursor_x, @cursor_y = cursor_position
    end

    def framebuffer_size : {Int32, Int32}
      {@framebuffer_width, @framebuffer_height}
    end

    def should_close? : Bool
      @closed || LibGLFW.window_should_close(@handle) != 0
    end

    def should_close=(value : Bool) : Bool
      LibGLFW.set_window_should_close(@handle, value ? 1 : 0) unless @handle.null?
      value
    end

    def show : Nil
      LibGLFW.show_window(@handle) unless @handle.null?
    end

    def hide : Nil
      LibGLFW.hide_window(@handle) unless @handle.null?
    end

    def focus : Nil
      LibGLFW.focus_window(@handle) unless @handle.null?
    end

    def visible? : Bool
      return false if @handle.null?
      LibGLFW.get_window_attrib(@handle, LibGLFW::WINDOW_ATTRIB_VISIBLE) != 0
    end

    def poll_events : Nil
      LibGLFW.poll_events
    end

    # Current cursor position in logical window pixels, matching Yoga layout.
    def cursor_position : {Float64, Float64}
      x = 0.0
      y = 0.0
      LibGLFW.get_cursor_pos(@handle, pointerof(x), pointerof(y))
      {x, y}
    end

    def window_size : {Int32, Int32}
      {@window_width, @window_height}
    end

    # Physical framebuffer pixels per logical window pixel.
    def content_scale : Float64
      return 1.0 if @window_width <= 0 || @window_height <= 0
      @framebuffer_width.to_f64 / @window_width
    end

    def clipboard_text : String
      pointer = LibGLFW.get_clipboard_string(@handle)
      pointer.null? ? "" : String.new(pointer)
    end

    def clipboard_text=(text : String) : String
      LibGLFW.set_clipboard_string(@handle, text.to_unsafe)
      text
    end

    # Apply an RGBA pixel buffer as the window/taskbar icon.
    def window_icon=(pixels : Pixels) : Pixels
      return pixels if @handle.null?
      image = LibGLFW::Image.new(
        width: pixels.width,
        height: pixels.height,
        pixels: pixels.data.to_unsafe,
      )
      LibGLFW.set_window_icon(@handle, 1, pointerof(image))
      pixels
    end

    # Set the standard cursor. Symbols such as `:pointer` and `:text` work too.
    def cursor=(value : Cursor | Symbol | String) : Cursor
      parsed = Cursor.parse(value)
      return parsed if @handle.null?
      return parsed if parsed == @current_cursor

      native = @cursors[parsed] ||= LibGLFW.create_standard_cursor(glfw_shape(parsed))
      LibGLFW.set_cursor(@handle, native)
      @current_cursor = parsed
      parsed
    end

    private def glfw_shape(cursor : Cursor) : Int32
      case cursor
      when .default?           then LibGLFW::CURSOR_ARROW
      when .pointer?           then LibGLFW::CURSOR_HAND
      when .text?              then LibGLFW::CURSOR_IBEAM
      when .crosshair?         then LibGLFW::CURSOR_CROSSHAIR
      when .resize_horizontal? then LibGLFW::CURSOR_HRESIZE
      when .resize_vertical?   then LibGLFW::CURSOR_VRESIZE
      when .not_allowed?       then LibGLFW::CURSOR_NOT_ALLOWED
      else                          LibGLFW::CURSOR_ARROW
      end
    end

    def refresh_sizes : Nil
      width = 0
      height = 0
      LibGLFW.get_framebuffer_size(@handle, pointerof(width), pointerof(height))
      window_width = 0
      window_height = 0
      LibGLFW.get_window_size(@handle, pointerof(window_width), pointerof(window_height))

      @framebuffer_width = width
      @framebuffer_height = height
      @window_width = window_width
      @window_height = window_height
    end

    # Display-name used in diagnostics and tests. Actual surface creation is
    # performed by WgpuRenderer through the native handle getters.
    def platform_name : String
      {% if flag?(:darwin) %}
        "cocoa"
      {% elsif flag?(:win32) %}
        "win32"
      {% else %}
        if !LibGLFW.get_wayland_display.null?
          "wayland"
        elsif !LibGLFW.get_x11_display.null?
          "x11"
        else
          "unknown"
        end
      {% end %}
    end

    def close : Nil
      return if @closed
      @closed = true

      unless @handle.null?
        @@registry.delete(@handle.address)
        @cursors.each_value { |cursor| LibGLFW.destroy_cursor(cursor) }
        @cursors.clear
        LibGLFW.destroy_window(@handle)
        @handle = Pointer(Void).null
      end
      self.class.release_initialization
    end

    def self.key_name(key : Int32) : String?
      case key
      when LibGLFW::KEY_SPACE     then "Space"
      when LibGLFW::KEY_ESCAPE    then "Escape"
      when LibGLFW::KEY_ENTER     then "Enter"
      when LibGLFW::KEY_TAB       then "Tab"
      when LibGLFW::KEY_BACKSPACE then "Backspace"
      when LibGLFW::KEY_INSERT    then "Insert"
      when LibGLFW::KEY_DELETE    then "Delete"
      when LibGLFW::KEY_LEFT      then "Left"
      when LibGLFW::KEY_RIGHT     then "Right"
      when LibGLFW::KEY_UP        then "Up"
      when LibGLFW::KEY_DOWN      then "Down"
      when LibGLFW::KEY_HOME      then "Home"
      when LibGLFW::KEY_END       then "End"
      when LibGLFW::KEY_PAGE_UP   then "PageUp"
      when LibGLFW::KEY_PAGE_DOWN then "PageDown"
      when 48..57, 65..90
        key.chr.to_s
      else
        nil
      end
    end

    def self.modifier_names(mods : Int32) : Array(String)
      names = [] of String
      names << "shift" if (mods & LibGLFW::MOD_SHIFT) != 0
      names << "control" if (mods & LibGLFW::MOD_CONTROL) != 0
      names << "alt" if (mods & LibGLFW::MOD_ALT) != 0
      names << "super" if (mods & LibGLFW::MOD_SUPER) != 0
      names
    end

    def self.last_error : String
      description = Pointer(LibC::Char).null
      code = LibGLFW.get_error(pointerof(description))
      text = description.null? ? "" : String.new(description)
      text.empty? ? "GLFW error #{code}" : "#{text} (GLFW error #{code})"
    end

    private def raise_glfw_error(context : String) : NoReturn
      raise GlfwError.new("#{context}: #{self.class.last_error}")
    end

    def self.acquire_initialization : Nil
      if @@window_count == 0
        if platform = ENV["CRUNE_GLFW_PLATFORM"]?
          hint =
            case platform.downcase
            when "x11"     then LibGLFW::PLATFORM_X11
            when "wayland" then LibGLFW::PLATFORM_WAYLAND
            when "win32"   then LibGLFW::PLATFORM_WIN32
            when "cocoa"   then LibGLFW::PLATFORM_COCOA
            else                nil
            end
          LibGLFW.init_hint(LibGLFW::PLATFORM, hint) if hint
        end

        unless LibGLFW.init == 1
          raise GlfwError.new("failed to initialize GLFW: #{last_error}")
        end
      end
      @@window_count += 1
    end

    def self.release_initialization : Nil
      return if @@window_count == 0
      @@window_count -= 1
      if @@window_count == 0
        LibGLFW.terminate
      end
    end

    def self.dispatch_cursor_pos(native : LibGLFW::Window, x : Float64, y : Float64) : Nil
      if window = @@registry[native.address]?
        window.handle_cursor_pos(x, y)
      end
    end

    def self.dispatch_mouse_button(native : LibGLFW::Window, button : Int32, action : Int32, mods : Int32) : Nil
      if window = @@registry[native.address]?
        window.handle_mouse_button(button, action, mods)
      end
    end

    def self.dispatch_key(native : LibGLFW::Window, key : Int32, scancode : Int32, action : Int32, mods : Int32) : Nil
      if window = @@registry[native.address]?
        window.handle_key(key, scancode, action, mods)
      end
    end

    def self.dispatch_char(native : LibGLFW::Window, codepoint : UInt32) : Nil
      if window = @@registry[native.address]?
        window.handle_char(codepoint)
      end
    end

    def self.dispatch_scroll(native : LibGLFW::Window, x_offset : Float64, y_offset : Float64) : Nil
      if window = @@registry[native.address]?
        window.handle_scroll(x_offset, y_offset)
      end
    end

    def self.dispatch_close(native : LibGLFW::Window) : Nil
      if window = @@registry[native.address]?
        window.handle_close
      end
    end

    def self.dispatch_drop(native : LibGLFW::Window, count : Int32, paths : UInt8**) : Nil
      if window = @@registry[native.address]?
        window.handle_drop(count, paths)
      end
    end

    def self.dispatch_framebuffer_size(native : LibGLFW::Window, width : Int32, height : Int32) : Nil
      if window = @@registry[native.address]?
        window.handle_framebuffer_size(width, height)
      end
    end

    def handle_cursor_pos(x : Float64, y : Float64) : Nil
      @cursor_x = x
      @cursor_y = y
      @on_cursor_pos.try &.call(@cursor_x, @cursor_y)
    end

    def handle_mouse_button(button : Int32, action : Int32, mods : Int32) : Nil
      @cursor_x, @cursor_y = cursor_position
      @on_mouse_button.try &.call(
        GlfwMouseButtonEvent.new(button, action, mods, @cursor_x, @cursor_y)
      )
    end

    def handle_key(key : Int32, scancode : Int32, action : Int32, mods : Int32) : Nil
      @on_key.try &.call(GlfwKeyEvent.new(key, scancode, action, mods))
    end

    def handle_char(codepoint : UInt32) : Nil
      return if codepoint > 0x10FFFF_u32
      return if codepoint >= 0xD800_u32 && codepoint <= 0xDFFF_u32

      @on_char.try &.call(codepoint.chr.to_s)
    end

    def handle_scroll(x_offset : Float64, y_offset : Float64) : Nil
      @on_scroll.try &.call(x_offset, y_offset)
    end

    def handle_close : Nil
      @on_close.try &.call
    end

    def handle_drop(count : Int32, paths : UInt8**) : Nil
      files = [] of String
      count.times do |index|
        pointer = paths[index]
        files << String.new(pointer) unless pointer.null?
      end
      @on_drop.try &.call(files)
    end

    def handle_framebuffer_size(width : Int32, height : Int32) : Nil
      @framebuffer_width = width
      @framebuffer_height = height
      window_width = 0
      window_height = 0
      LibGLFW.get_window_size(@handle, pointerof(window_width), pointerof(window_height))
      @window_width = window_width
      @window_height = window_height
      @on_resize.try &.call(width, height)
    end
  end
end
