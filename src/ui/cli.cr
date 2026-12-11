require "option_parser"
require "./app"
require "./script_runner"
require "./compact_tree"
require "./mcp_server"

module Crune
  # Standard command-line entry point shared by apps and examples, so every
  # Crune program supports the same agent-facing flags:
  #
  # ```
  # Crune::CLI.run("Counter", 400, 300) do |options|
  #   Crune.app("Counter", options.width, options.height,
  #     theme: options.theme, renderer: options.renderer) do
  #     text "Hello"
  #   end
  # end
  # ```
  #
  # ```text
  # --headless            render offscreen; implied by output flags
  # --renderer NAME       wgpu (default) or software
  # --theme NAME          dark (default) or light
  # --script FILE         run a JSON flow first
  # --screenshot FILE     write a PNG
  # --dump-tree FILE      write the tree as JSON (--compact for CompactTree)
  # --advance SECONDS     fast-forward animations
  # --mcp                 serve the Model Context Protocol on stdio
  # --window              with --mcp, also open the desktop window
  # --width/--height PX   viewport size
  # ```
  module CLI
    class Options
      property title : String
      property width : Int32
      property height : Int32
      property? headless : Bool = false
      property? window : Bool = false
      property? mcp : Bool = false
      property? compact : Bool = false
      property renderer_name : String = "wgpu"
      property theme_name : String = "dark"
      property screenshot_path : String?
      property tree_path : String?
      property script_path : String?
      property advance_seconds : Float64 = 0.0

      @renderer : Renderer?

      def initialize(@title : String, @width : Int32, @height : Int32)
      end

      # The renderer chosen by `--renderer`, created once.
      def renderer : Renderer
        @renderer ||=
          case renderer_name
          when "wgpu"     then WgpuRenderer.new
          when "software" then SoftwareRenderer.new
          else
            raise ArgumentError.new("unknown renderer #{renderer_name.inspect}; expected wgpu or software")
          end
      end

      def theme : Theme
        case theme_name
        when "dark"  then Theme.dark
        when "light" then Theme.light
        else
          raise ArgumentError.new("unknown theme #{theme_name.inspect}; expected dark or light")
        end
      end

      # Output flags imply a headless run; `--mcp` is headless unless
      # `--window` is given.
      def headless_mode? : Bool
        return !window? if mcp?
        headless? || !screenshot_path.nil? || !tree_path.nil? || !script_path.nil?
      end
    end

    def self.parse(title : String, width : Int32, height : Int32, args : Array(String) = ARGV) : Options
      options = Options.new(title, width, height)
      OptionParser.parse(args) do |parser|
        parser.banner = "Usage: #{PROGRAM_NAME} [options]"
        parser.on("--headless", "Render offscreen without opening a window") { options.headless = true }
        parser.on("--renderer NAME", "Rendering backend: wgpu (default) or software") { |name| options.renderer_name = name.downcase }
        parser.on("--theme NAME", "Theme: dark (default) or light") { |name| options.theme_name = name.downcase }
        parser.on("--screenshot FILE", "Write the rendered frame as PNG") { |path| options.screenshot_path = path }
        parser.on("--dump-tree FILE", "Write the accessibility/layout tree as JSON") { |path| options.tree_path = path }
        parser.on("--compact", "Write --dump-tree in the compact agent format") { options.compact = true }
        parser.on("--script FILE", "Run deterministic flow actions before output") { |path| options.script_path = path }
        parser.on("--advance SECONDS", "Fast-forward animations by N seconds") { |value| options.advance_seconds = value.to_f }
        parser.on("--mcp", "Serve the Model Context Protocol on stdin/stdout") { options.mcp = true }
        parser.on("--window", "With --mcp, also open the desktop window") { options.window = true }
        parser.on("--width PIXELS", "Window/viewport width (default: #{width})") { |value| options.width = value.to_i }
        parser.on("--height PIXELS", "Window/viewport height (default: #{height})") { |value| options.height = value.to_i }
        parser.on("-h", "--help", "Show this help") do
          puts parser
          exit
        end
        parser.invalid_option { |flag| abort "unknown option #{flag}\n#{parser}" }
      end

      abort "width and height must be positive" if options.width < 1 || options.height < 1
      abort "advance must not be negative" if options.advance_seconds < 0
      if !options.headless_mode? && options.renderer_name != "wgpu"
        abort "windowed mode requires --renderer wgpu; use --headless for the software renderer"
      end
      options
    end

    # Parse ARGV, build the app with the block, then run the requested mode:
    # headless output, an MCP server, or the desktop window.
    def self.run(title : String, width : Int32 = 640, height : Int32 = 480, args : Array(String) = ARGV, & : Options -> App) : Nil
      options = parse(title, width, height, args)
      # Keep stdout clean for the MCP protocol.
      log = options.mcp? ? STDERR : STDOUT
      app = begin
        yield options
      rescue ex : ArgumentError
        abort ex.message
      end

      begin
        app.tick
        options.script_path.try { |path| ScriptRunner.run(app, path) }
        app.advance_time(options.advance_seconds.seconds) if options.advance_seconds > 0

        if options.mcp?
          server = MCPServer.new(app, title)
          if options.headless_mode?
            log.puts "#{title}: serving MCP on stdio"
            server.serve
          else
            spawn { server.serve }
            app.run_windowed(title: title, width: options.width, height: options.height)
          end
        elsif options.headless_mode?
          write_outputs(app, options, log)
        else
          log.puts "window: #{title} (#{options.width}x#{options.height}) — close it to quit"
          app.run_windowed(title: title, width: options.width, height: options.height)
        end
      rescue ex : GlfwError
        STDERR.puts "GLFW window creation failed: #{ex.message}"
        STDERR.puts "Use --headless for offscreen PNG/JSON output."
        exit 1
      rescue ex : WGPU::Error
        STDERR.puts "wgpu rendering failed: #{ex.message}"
        STDERR.puts "Retry with --headless --renderer software to use the CPU fallback."
        exit 1
      rescue ex : ExpectationFailed
        STDERR.puts ex.message
        exit 2
      ensure
        app.renderer.close
      end
    end

    private def self.write_outputs(app : App, options : Options, log : IO) : Nil
      if path = options.screenshot_path
        frame = app.screenshot(path)
        log.puts "screenshot: #{path} (#{frame.width}x#{frame.height})"
        if wgpu = app.renderer.as?(WgpuRenderer)
          log.puts "renderer: wgpu (#{wgpu.adapter_description})"
        else
          log.puts "renderer: software"
        end
      end

      if path = options.tree_path
        if options.compact?
          directory = File.dirname(path)
          Dir.mkdir_p(directory) unless directory.empty? || Dir.exists?(directory)
          File.write(path, app.compact_tree.to_pretty_json + "\n")
          log.puts "tree: #{path} (compact)"
        else
          snapshot = app.dump_tree(path)
          log.puts "tree: #{path} (#{snapshot.root.children.size} root children)"
        end
      end

      if options.screenshot_path.nil? && options.tree_path.nil?
        log.puts(options.compact? ? app.compact_tree.to_pretty_json : app.tree_snapshot.to_pretty_json)
      end
    end
  end
end
