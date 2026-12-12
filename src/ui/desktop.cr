require "./theme"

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

  # One tray menu entry. Tray backends execute `command` as a shell command.
  record TrayItem, label : String, command : String

  # Best-effort system tray integration.
  #
  # On Linux this uses `yad --notification` when available; other platforms and
  # hosts without `yad` report `available? == false` and `show` returns false.
  # Menu entries run external commands rather than in-process callbacks because
  # the tray is a separate process.
  class Tray
    getter icon : String?
    getter tooltip : String
    getter items : Array(TrayItem)

    @process : Process?

    def initialize(
      @icon : String? = nil,
      @tooltip : String = "Crune",
      items : Array(TrayItem) = [] of TrayItem,
    )
      @items = items
      @process = nil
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

    def show : Bool
      return false unless available?

      close
      args = ["--notification"]
      args << "--image=#{icon}" if icon
      args << "--text=#{tooltip}"
      unless items.empty?
        menu = items.map { |item| "#{item.label.gsub('!', "\\!")}!#{item.command}" }.join('|')
        args << "--menu=#{menu}"
      end
      @process = Process.new(
        "yad",
        args,
        input: Process::Redirect::Close,
        output: Process::Redirect::Close,
        error: Process::Redirect::Close,
      )
      true
    rescue IO::Error
      @process = nil
      false
    end

    def close : Nil
      if process = @process
        begin
          process.terminate
        rescue IO::Error
        end
        @process = nil
      end
    end
  end
end
