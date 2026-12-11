require "option_parser"
require "../src/crune"

# A gallery that exercises the v1.0 surface: the block DSL, dark/light themes,
# focus, text input, scripted typing/clicking/scrolling, and clipped overflow.
#
#   crystal run examples/gallery.cr
#   crystal run examples/gallery.cr -- \
#     --headless --script examples/gallery-flow.json \
#     --screenshot gallery.png --dump-tree gallery_tree.json

width = 960
height = 640
screenshot_path : String? = nil
tree_path : String? = nil
script_path : String? = nil
headless = false
renderer_name = "wgpu"
theme_name = "dark"

OptionParser.parse do |parser|
  parser.banner = "Usage: crystal run examples/gallery.cr -- [options]"
  parser.on("--headless", "Render offscreen without opening a GLFW window") { headless = true }
  parser.on("--renderer NAME", "Rendering backend: wgpu (default) or software") { |name| renderer_name = name.downcase }
  parser.on("--theme NAME", "Theme: dark (default) or light") { |name| theme_name = name.downcase }
  parser.on("--screenshot FILE", "Headless only: write the rendered frame as PNG") { |path| screenshot_path = path }
  parser.on("--dump-tree FILE", "Headless only: write the accessibility tree as JSON") { |path| tree_path = path }
  parser.on("--script FILE", "Run deterministic flow actions before rendering") { |path| script_path = path }
  parser.on("--width PIXELS", "Window/viewport width") { |value| width = value.to_i }
  parser.on("--height PIXELS", "Window/viewport height") { |value| height = value.to_i }
  parser.on("-h", "--help", "Show this help") do
    puts parser
    exit
  end
end

if width < 1 || height < 1
  abort "width and height must be positive"
end

headless_mode = headless || !screenshot_path.nil? || !tree_path.nil? || !script_path.nil?

renderer =
  case renderer_name
  when "wgpu"     then Crune::WgpuRenderer.new
  when "software" then Crune::SoftwareRenderer.new
  else
    abort "unknown renderer #{renderer_name.inspect}; expected wgpu or software"
  end

if !headless_mode && !renderer.is_a?(Crune::WgpuRenderer)
  abort "windowed mode requires --renderer wgpu; use --headless for the software renderer"
end

theme =
  case theme_name
  when "dark"  then Crune::Theme.dark
  when "light" then Crune::Theme.light
  else
    abort "unknown theme #{theme_name.inspect}; expected dark or light"
  end

inter_path = File.expand_path("../assets/fonts/InterVariable.ttf", __DIR__)
Crune::Fonts.register("inter", inter_path)
Crune::Fonts.default = "inter"

activity_count = 12
status_label = nil
activity_label = nil
project_input = nil

app = Crune.app("Crune Gallery", width, height, theme: theme, renderer: renderer) do
  row height: 58.0, gap: 14.0 do
    column gap: 2.0 do
      text "Crune Gallery", id: "title", font_family: "inter", font_size: 28
      text "A compact tour of the v1.0 widget surface",
        id: "subtitle", font_family: "inter", font_size: 12, color: theme.text_muted
    end
    spacer
    text "v1.0", id: "version", font_family: "inter", font_size: 12, color: theme.primary
  end

  row flex_grow: 1.0, gap: 16.0 do
    column width: 226.0, padding: 18.0, gap: 9.0,
      background: theme.surface, border: theme.border, border_width: 1.0 do
      text "WORKSPACE", id: "workspace-label", font_family: "inter", font_size: 10, color: theme.text_muted
      button "Overview", id: "nav-overview", height: 38.0, padding: 10.0,
        font_family: "inter", font_size: 13, background: theme.primary do
        status_label.not_nil!.label = "Overview selected"
      end
      button "Components", id: "nav-components", height: 38.0, padding: 10.0,
        font_family: "inter", font_size: 13, background: theme.surface_hover,
        foreground: theme.text, border: theme.border, border_width: 1.0 do
        status_label.not_nil!.label = "Components selected"
      end
      button "Accessibility", id: "nav-accessibility", height: 38.0, padding: 10.0,
        font_family: "inter", font_size: 13, background: theme.surface_hover,
        foreground: theme.text, border: theme.border, border_width: 1.0 do
        status_label.not_nil!.label = "Accessibility tree ready"
      end
      spacer
      text "Inter typography", id: "font-note", font_family: "inter", font_size: 12, color: theme.text_muted
      text "Yoga layout · wgpu quads", id: "stack-note", font_family: "inter", font_size: 11, color: theme.text_muted
    end

    column flex_grow: 1.0, gap: 12.0 do
      row height: 40.0, gap: 10.0 do
        column gap: 2.0 do
          text "Overview", id: "overview-title", font_family: "inter", font_size: 20
          text "Everything on this canvas is inspectable JSON",
            id: "overview-subtitle", font_family: "inter", font_size: 11, color: theme.text_muted
        end
        spacer
        button "New item", id: "new-item", width: 108.0, height: 38.0, padding: 10.0,
          font_family: "inter", font_size: 13 do
          activity_count += 1
          activity_label.not_nil!.label = "#{activity_count} items"
          status_label.not_nil!.label = "Added activity item #{activity_count}"
        end
      end

      row height: 86.0, gap: 12.0 do
        box flex_grow: 1.0, padding: 14.0, gap: 4.0,
          background: theme.surface, border: theme.border, border_width: 1.0 do
          text "ITEMS", id: "metric-items-label", font_family: "inter", font_size: 10, color: theme.text_muted
          activity_label = text "12 items", id: "items-count", font_family: "inter", font_size: 24
        end
        box flex_grow: 1.0, padding: 14.0, gap: 4.0,
          background: theme.surface, border: theme.border, border_width: 1.0 do
          text "FOCUSABLE", id: "metric-focus-label", font_family: "inter", font_size: 10, color: theme.text_muted
          text "6 nodes", id: "focus-count", font_family: "inter", font_size: 24
        end
        box flex_grow: 1.0, padding: 14.0, gap: 4.0,
          background: theme.surface, border: theme.border, border_width: 1.0 do
          text "RENDERER", id: "metric-renderer-label", font_family: "inter", font_size: 10, color: theme.text_muted
          text renderer_name == "wgpu" ? "wgpu" : "software", id: "renderer-name", font_family: "inter", font_size: 24
        end
      end

      column flex_grow: 1.0, padding: 18.0, gap: 10.0,
        background: theme.surface, border: theme.border, border_width: 1.0 do
        row height: 44.0, gap: 8.0 do
          project_input = text_input "Project name", id: "project-name", value: "Crune v1",
            height: 44.0, flex_grow: 1.0, font_family: "inter", font_size: 14,
            background: theme.background, border: theme.border
          button "Add note", id: "add-note", width: 100.0, height: 44.0, padding: 10.0,
            font_family: "inter", font_size: 13 do
            value = project_input.not_nil!.value
            status_label.not_nil!.label = value.empty? ? "Type a project name first" : "Saved note for #{value}"
          end
        end

        text "ACTIVITY", id: "activity-label", font_family: "inter", font_size: 10, color: theme.text_muted
        scroll_view id: "activity", flex_grow: 1.0, height: 150.0, padding: 4.0, gap: 6.0,
          background: theme.background, border: theme.border, border_width: 1.0 do
          10.times do |index|
            box height: 38.0, padding: 10.0, gap: 6.0,
              direction: :row, background: index == 0 ? theme.surface_hover : theme.surface,
              border: theme.border, border_width: 1.0 do
              text "•", id: "activity-dot-#{index}", font_family: "inter", font_size: 14, color: theme.primary
              text "Activity item #{index + 1}",
                id: "activity-item-#{index}", font_family: "inter", font_size: 13
              spacer
              text index < 3 ? "today" : "#{index + 1}d",
                id: "activity-time-#{index}", font_family: "inter", font_size: 11, color: theme.text_muted
            end
          end
        end

        status_label = text "Ready · tab cycles focus · wheel scrolls activity",
          id: "status", font_family: "inter", font_size: 11, color: theme.text_muted
      end
    end
  end

  row height: 18.0 do
    text "Every rectangle, glyph, clip, and focus flag is available through tree_snapshot",
      id: "footer", font_family: "inter", font_size: 10, color: theme.text_muted
  end
end

begin
  app.tick
  Crune::ScriptRunner.run(app, script_path.not_nil!) if script_path

  if headless_mode
    if path = screenshot_path
      frame = app.screenshot(path)
      puts "screenshot: #{path} (#{frame.width}x#{frame.height})"
      if wgpu = renderer.as?(Crune::WgpuRenderer)
        puts "renderer: wgpu (#{wgpu.adapter_description})"
      else
        puts "renderer: software"
      end
    end

    if path = tree_path
      snapshot = app.dump_tree(path)
      puts "tree: #{path} (#{snapshot.root.children.size} root children)"
    end

    if screenshot_path.nil? && tree_path.nil?
      puts app.tree_snapshot.to_pretty_json
    end
  else
    puts "window: Crune Gallery (#{width}x#{height}) — close it to quit"
    app.run_windowed(title: "Crune Gallery", width: width, height: height)
    puts "window closed"
  end
rescue ex : Crune::GlfwError
  STDERR.puts "GLFW window creation failed: #{ex.message}"
  STDERR.puts "Use --headless for offscreen PNG/JSON output."
  exit 1
rescue ex : WGPU::Error
  STDERR.puts "wgpu rendering failed: #{ex.message}"
  STDERR.puts "Retry with --headless --renderer software to use the CPU fallback."
  exit 1
ensure
  renderer.close
end
