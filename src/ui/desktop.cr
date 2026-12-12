require "./theme"
require "uri"

module Crune
  # OS integration helpers with graceful headless fallbacks.
  #
  # File dialogs use `zenity` or `kdialog` on Linux, `osascript` on macOS, and
  # PowerShell on Windows. Commands receive their arguments directly (no shell),
  # so titles and filters cannot inject commands.
  module Desktop
    extend self

    # True when this platform has a usable native file-dialog backend.
    def file_dialog_available? : Bool
      {% if flag?(:darwin) %}
        executable?("osascript")
      {% elsif flag?(:win32) %}
        true
      {% else %}
        executable?("zenity") || executable?("kdialog")
      {% end %}
    end

    def open_file(title : String = "Open file", *, filter : String? = nil) : String?
      {% if flag?(:darwin) %}
        script = "POSIX path of (choose file with prompt \"#{apple_string(title)}\")"
        capture("osascript", ["-e", script])
      {% elsif flag?(:win32) %}
        script = "Add-Type -AssemblyName System.Windows.Forms; " \
                 "$d = New-Object System.Windows.Forms.OpenFileDialog; " \
                 "$d.Title = #{powershell_string(title)}; " \
                 "if ($d.ShowDialog() -eq 'OK') { $d.FileName }"
        capture("powershell", ["-NoProfile", "-Command", script])
      {% else %}
        if executable?("zenity")
          args = ["--file-selection", "--title=#{title}"]
          args << "--file-filter=#{filter}" if filter
          capture("zenity", args)
        elsif executable?("kdialog")
          args = ["--title", title, "--getopenfilename", "."]
          args << filter if filter
          capture("kdialog", args)
        end
      {% end %}
    end

    # Select one or more files. Returns an empty array when the dialog is
    # cancelled or no backend is available.
    def open_files(title : String = "Open files", *, filter : String? = nil) : Array(String)
      text =
        {% if flag?(:darwin) %}
          script = <<-APPLESCRIPT
            set theFiles to choose file with prompt "#{apple_string(title)}" with multiple selections allowed
            set out to ""
            repeat with f in theFiles
              set out to out & POSIX path of f & linefeed
            end repeat
            return out
            APPLESCRIPT
          capture("osascript", ["-e", script])
        {% elsif flag?(:win32) %}
          script = "Add-Type -AssemblyName System.Windows.Forms; " \
                   "$d = New-Object System.Windows.Forms.OpenFileDialog; " \
                   "$d.Title = #{powershell_string(title)}; " \
                   "$d.Multiselect = $true; " \
                   "if ($d.ShowDialog() -eq 'OK') { $d.FileNames -join [Environment]::NewLine }"
          capture("powershell", ["-NoProfile", "-Command", script])
        {% else %}
          if executable?("zenity")
            args = ["--file-selection", "--multiple", "--title=#{title}"]
            args << "--file-filter=#{filter}" if filter
            capture("zenity", args)
          elsif executable?("kdialog")
            args = ["--title", title, "--getopenfilename", "."]
            args << filter if filter
            args << "--multiple" << "--separate-output"
            capture("kdialog", args)
          end
        {% end %}

      return [] of String unless text
      text.split('\n').flat_map(&.split('|')).map(&.strip).reject(&.empty?)
    end

    def save_file(
      title : String = "Save file",
      *,
      default_name : String? = nil,
      filter : String? = nil,
    ) : String?
      {% if flag?(:darwin) %}
        default_clause = default_name ? " default name \"#{apple_string(default_name)}\"" : ""
        script = "POSIX path of (choose file name with prompt \"#{apple_string(title)}\"#{default_clause})"
        capture("osascript", ["-e", script])
      {% elsif flag?(:win32) %}
        name_clause = default_name ? "$d.FileName = #{powershell_string(default_name)}; " : ""
        script = "Add-Type -AssemblyName System.Windows.Forms; " \
                 "$d = New-Object System.Windows.Forms.SaveFileDialog; " \
                 "$d.Title = #{powershell_string(title)}; " \
                 "#{name_clause}" \
                 "if ($d.ShowDialog() -eq 'OK') { $d.FileName }"
        capture("powershell", ["-NoProfile", "-Command", script])
      {% else %}
        if executable?("zenity")
          args = ["--file-selection", "--save", "--confirm-overwrite", "--title=#{title}"]
          args << "--filename=#{default_name}" if default_name
          args << "--file-filter=#{filter}" if filter
          capture("zenity", args)
        elsif executable?("kdialog")
          args = ["--title", title, "--getsavefilename", default_name || "."]
          args << filter if filter
          capture("kdialog", args)
        end
      {% end %}
    end

    def select_directory(title : String = "Select folder") : String?
      {% if flag?(:darwin) %}
        script = "POSIX path of (choose folder with prompt \"#{apple_string(title)}\")"
        capture("osascript", ["-e", script])
      {% elsif flag?(:win32) %}
        script = "Add-Type -AssemblyName System.Windows.Forms; " \
                 "$d = New-Object System.Windows.Forms.FolderBrowserDialog; " \
                 "$d.Description = #{powershell_string(title)}; " \
                 "if ($d.ShowDialog() -eq 'OK') { $d.SelectedPath }"
        capture("powershell", ["-NoProfile", "-Command", script])
      {% else %}
        if executable?("zenity")
          capture("zenity", ["--file-selection", "--directory", "--title=#{title}"])
        elsif executable?("kdialog")
          capture("kdialog", ["--title", title, "--getexistingdirectory", "."])
        end
      {% end %}
    end

    # The file-list clipboard as absolute paths, or nil when unavailable.
    # Linux uses the `text/uri-list` MIME type through wl-clipboard or xclip.
    def clipboard_files : Array(String)?
      return nil unless text = read_clipboard_type("text/uri-list")

      paths = text.split('\n').compact_map do |line|
        line = line.strip
        next if line.empty? || line.starts_with?('#') || !line.starts_with?("file://")
        file_uri_to_path(line)
      end
      paths.empty? ? nil : paths
    end

    # Replace the clipboard with a file list. Returns false when no supported
    # backend is available.
    def write_clipboard_files(paths : Enumerable(String)) : Bool
      uris = paths.map { |path| "file://#{URI.encode_path(File.expand_path(path))}" }
      return false if uris.empty?
      write_clipboard_type(uris.join('\n'), "text/uri-list")
    end

    # Decode a PNG from the clipboard, or nil when unavailable.
    def clipboard_image : Pixels?
      bytes = read_clipboard_bytes("image/png")
      return nil unless bytes
      Pixels.from_png(bytes)
    rescue
      nil
    end

    # Encode an image as PNG and place it on the clipboard.
    def write_clipboard_image(pixels : Pixels) : Bool
      write_clipboard_bytes(pixels.to_png, "image/png")
    end

    def clipboard_files_available? : Bool
      executable?("wl-copy") || executable?("xclip")
    end

    def clipboard_image_available? : Bool
      executable?("wl-paste") || executable?("xclip")
    end

    private def read_clipboard_type(mime : String) : String?
      bytes = read_clipboard_bytes(mime)
      bytes ? String.new(bytes) : nil
    end

    private def read_clipboard_bytes(mime : String) : Bytes?
      if executable?("wl-paste")
        if bytes = capture_bytes("wl-paste", ["--type", mime])
          return bytes unless bytes.empty?
        end
      end
      if executable?("xclip")
        if bytes = capture_bytes("xclip", ["-selection", "clipboard", "-t", mime, "-o"])
          return bytes unless bytes.empty?
        end
      end
      nil
    end

    private def write_clipboard_type(text : String, mime : String) : Bool
      write_clipboard_bytes(text.to_slice, mime)
    end

    private def write_clipboard_bytes(data : Bytes, mime : String) : Bool
      if executable?("wl-copy")
        return true if write_process("wl-copy", ["--type", mime], data)
      end
      if executable?("xclip")
        return true if write_process("xclip", ["-selection", "clipboard", "-t", mime, "-i"], data)
      end
      false
    end

    private def write_process(command : String, args : Array(String), data : Bytes) : Bool
      input = IO::Memory.new(data)
      status = Process.run(command, args, input: input, output: Process::Redirect::Close, error: Process::Redirect::Close)
      status.success?
    rescue IO::Error
      false
    end

    private def capture_bytes(command : String, args : Array(String)) : Bytes?
      output = IO::Memory.new
      status = Process.run(command, args, output: output, error: Process::Redirect::Close)
      return nil unless status.success?
      bytes = output.to_slice
      bytes.empty? ? nil : bytes.dup
    rescue IO::Error
      nil
    end

    private def file_uri_to_path(uri : String) : String
      path = URI.decode(uri[7..])
      if path.size >= 3 && path[0] == '/' && path[2] == ':'
        path = path[1..]
      end
      path
    end

    # Whether the OS prefers a dark appearance. Returns nil when it cannot be
    # determined (for example on a bare headless host).
    #
    # `CRUNE_DARK_MODE=1` or `=0` overrides the query, which is useful in tests.
    def dark_mode? : Bool?
      if override = ENV["CRUNE_DARK_MODE"]?
        case override.downcase
        when "1", "true", "yes", "dark"  then return true
        when "0", "false", "no", "light" then return false
        end
      end

      {% if flag?(:darwin) %}
        if value = capture("defaults", ["read", "-g", "AppleInterfaceStyle"])
          return value.downcase.includes?("dark")
        end
        false
      {% elsif flag?(:win32) %}
        value = capture("reg", [
          "query",
          "HKCU\\Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize",
          "/v",
          "AppsUseLightTheme",
        ])
        if value
          return true if value.includes?("0x0")
          return false if value.includes?("0x1")
        end
        nil
      {% else %}
        if scheme = capture("gsettings", ["get", "org.gnome.desktop.interface", "color-scheme"])
          downcased = scheme.downcase
          return true if downcased.includes?("dark")
          return false if downcased.includes?("light") || downcased.includes?("default")
        end

        if theme = ENV["GTK_THEME"]? || ENV["QT_STYLE_OVERRIDE"]?
          return theme.downcase.includes?("dark")
        end
        nil
      {% end %}
    end

    # The matching built-in theme, falling back to `default_theme` when the OS
    # preference is unknown.
    def system_theme(default_theme : Theme = Theme.dark) : Theme
      case dark_mode?
      when true  then Theme.dark
      when false then Theme.light
      else            default_theme
      end
    end

    # True when `name` resolves to an executable on PATH.
    def executable?(name : String) : Bool
      path = ENV["PATH"]?
      return false unless path

      separator = {% if flag?(:win32) %} ';' {% else %} ':' {% end %}
      path.split(separator).any? do |directory|
        next false if directory.empty?
        candidate = File.join(directory, name)
        begin
          File.file?(candidate) && File::Info.executable?(candidate)
        rescue IO::Error
          false
        end
      end
    end

    private def capture(command : String, args : Array(String)) : String?
      output = IO::Memory.new
      status = Process.run(
        command,
        args,
        output: output,
        error: Process::Redirect::Close,
      )
      return nil unless status.success?
      text = output.to_s.strip
      text.empty? ? nil : text
    rescue IO::Error
      nil
    end

    private def apple_string(value : String) : String
      value.gsub('\\') { "\\\\" }.gsub('"') { "\\\"" }
    end

    private def powershell_string(value : String) : String
      "'#{value.gsub('\'', "''")}'"
    end
  end

  # A cross-process exclusive lock. The lock is released automatically when the
  # process exits, and `acquired?` tells the caller whether it is the primary
  # instance.
  class SingleInstance
    getter path : String
    getter? acquired : Bool

    @file : File?

    def initialize(name : String, *, directory : String? = nil)
      safe_name = name.gsub(/[^A-Za-z0-9._-]/, "_")
      base = directory || self.class.runtime_directory
      Dir.mkdir_p(base) unless Dir.exists?(base)
      @path = File.join(base, "#{safe_name}.lock")
      @file = File.open(@path, "w")
      @acquired = begin
        @file.not_nil!.flock_exclusive(blocking: false)
        true
      rescue IO::Error
        false
      end
    end

    def close : Nil
      if file = @file
        begin
          file.flock_unlock if @acquired
        rescue IO::Error
        end
        file.close
        @file = nil
      end
      @acquired = false
    end

    def self.runtime_directory : String
      ENV["XDG_RUNTIME_DIR"]? || Dir.tempdir
    end
  end

  # One tray menu entry. `command` runs an external shell command; `action`
  # is an in-process callback. `action` wins when both are set.
  record TrayItem,
    label : String,
    command : String? = nil,
    action : Proc(Nil)? = nil,
    enabled : Bool = true

  # System tray integration.
  #
  # On Linux the backend is `yad --notification --listen`, which supports live
  # tooltip/icon/menu updates and hide/show without restarting the process.
  # Menu callbacks run in-process through a small action file polled by a
  # background fiber (or manually via `poll`). Other platforms report
  # `available? == false`.
  class Tray
    POLL_INTERVAL = 50.milliseconds

    getter icon : String?
    getter tooltip : String
    getter items : Array(TrayItem)
    getter? visible : Bool
    property auto_poll : Bool

    @process : Process?
    @action_path : String?
    @click_action : Proc(Nil)?
    @show_handler : Proc(Nil)?
    @hide_handler : Proc(Nil)?
    @reopen_handler : Proc(Nil)?
    @poll_running : Bool

    def initialize(
      @icon : String? = nil,
      @tooltip : String = "Crune",
      items : Array(TrayItem) = [] of TrayItem,
    )
      @items = items
      @process = nil
      @visible = false
      @auto_poll = true
      @poll_running = false
    end

    def self.available? : Bool
      {% if flag?(:linux) %}
        Desktop.executable?("yad")
      {% else %}
        false
      {% end %}
    end

    def available? : Bool
      self.class.available?
    end

    # Replace the tooltip. Applied live when the tray is showing.
    def tooltip=(value : String) : String
      @tooltip = value
      update_backend
      value
    end

    # Replace the icon. Applied live when the tray is showing.
    def icon=(value : String?) : String?
      @icon = value
      update_backend
      value
    end

    # Replace menu entries. Actions added here are in-process callbacks.
    def items=(value : Array(TrayItem)) : Array(TrayItem)
      @items = value
      update_backend
      value
    end

    # Called when the tray icon itself is activated (left click).
    def on_click(&handler : -> _) : Nil
      @click_action = -> {
        handler.call
        nil
      }
    end

    def on_show(&handler : -> _) : Nil
      @show_handler = -> {
        handler.call
        nil
      }
    end

    def on_hide(&handler : -> _) : Nil
      @hide_handler = -> {
        handler.call
        nil
      }
    end

    # Called when a hidden tray becomes visible again.
    def on_reopen(&handler : -> _) : Nil
      @reopen_handler = -> {
        handler.call
        nil
      }
    end

    def show : Bool
      return true if @visible && @process && !@process.not_nil!.terminated?
      return false unless available?

      was_hidden = !@visible || @process.nil?
      unless ensure_process
        return false
      end

      @visible = true
      send_command("visible:true")
      if was_hidden
        @show_handler.try &.call
        @reopen_handler.try &.call
      end
      true
    end

    def hide : Nil
      return unless @visible
      @visible = false
      send_command("visible:false")
      @hide_handler.try &.call
    end

    def reopen : Bool
      show
    end

    # Dispatch pending menu/icon actions. Called by the background poller when
    # `auto_poll` is true; call it from an app frame handler when polling
    # manually.
    def poll : Nil
      path = @action_path
      return unless path && File.exists?(path)

      data = File.read(path)
      return if data.empty?
      File.write(path, "")
      data.each_line do |line|
        index = line.strip.to_i?
        next unless index
        if index == -1
          @click_action.try &.call
        else
          item = @items[index]?
          item.action.try &.call if item && item.enabled
        end
      end
    rescue IO::Error
      # Another poll may have truncated the file; ignore.
    end

    def close : Nil
      @poll_running = false
      if process = @process
        begin
          process.input.puts("quit")
          process.input.flush
        rescue IO::Error
        end
        begin
          process.terminate
        rescue IO::Error
        end
        @process = nil
      end
      @visible = false
      if path = @action_path
        File.delete(path) if File.exists?(path)
        @action_path = nil
      end
    end

    private def ensure_process : Bool
      if process = @process
        return true unless process.terminated?
        @process = nil
      end
      path = ensure_action_file
      File.write(path, "")

      menu = menu_string(path)
      args = [
        "--notification",
        "--listen",
        "--no-middle",
        "--command=#{click_command(path)}",
      ]
      args << "--image=#{icon}" if icon
      args << "--text=#{tooltip.gsub('\n', ' ')}"
      args << "--menu=#{menu}" unless menu.empty?
      @process = Process.new(
        "yad",
        args,
        input: Process::Redirect::Pipe,
        output: Process::Redirect::Close,
        error: Process::Redirect::Close,
      )
      start_polling
      true
    rescue IO::Error
      @process = nil
      false
    end

    private def update_backend : Nil
      return unless process = @process
      send_command("tooltip:#{tooltip.gsub('\n', ' ')}")
      send_command("icon:#{icon}") if icon
      path = ensure_action_file
      send_command("menu:#{menu_string(path)}")
      send_command("action:#{click_command(path)}")
    end

    private def send_command(command : String) : Nil
      return unless process = @process
      process.input.puts(command)
      process.input.flush
    rescue IO::Error
      @process = nil
    end

    private def start_polling : Nil
      return unless @auto_poll
      return if @poll_running
      @poll_running = true
      spawn do
        while @poll_running
          sleep POLL_INTERVAL
          poll
        end
        @poll_running = false
      end
    end

    private def ensure_action_file : String
      if path = @action_path
        return path
      end
      path = File.tempname("crune-tray", ".actions")
      File.open(path, "w", perm: 0o600) { }
      @action_path = path
      path
    end

    private def click_command(path : String) : String
      if @click_action
        "echo -1 >> #{shell_quote(path)}"
      else
        "menu"
      end
    end

    private def action_command(index : Int32, path : String) : String
      "echo #{index} >> #{shell_quote(path)}"
    end

    private def menu_string(path : String) : String
      @items.map_with_index do |item, index|
        label = escape_menu_label(item.label)
        command =
          if !item.enabled
            ""
          elsif item.action
            action_command(index, path)
          else
            item.command || ""
          end
        "#{label}!#{command}"
      end.join('|')
    end

    private def escape_menu_label(label : String) : String
      label.gsub('\\', "\\\\").gsub('|', "\\|").gsub('!', "\\!")
    end

    private def shell_quote(value : String) : String
      "'#{value.gsub('\'', "'\\''")}'"
    end
  end
end
