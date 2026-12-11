require "option_parser"
require "../src/crune"

# Crune live/headless counter, built with the block DSL.
#
# Windowed:
#   crystal run examples/hello.cr
#
# Headless:
#   crystal run examples/hello.cr -- \
#     --headless --screenshot frame.png --dump-tree tree.json
#
# Scripted:
#   crystal run examples/hello.cr -- \
#     --headless --script examples/hello-flow.json \
#     --screenshot frame.png --dump-tree tree.json

width = 640
height = 480
screenshot_path : String? = nil
tree_path : String? = nil
script_path : String? = nil
advance_seconds = 0
headless = false
renderer_name = "wgpu"

OptionParser.parse do |parser|
  parser.banner = "Usage: crystal run examples/hello.cr -- [options]"
  parser.on("--headless", "Render offscreen without opening a GLFW window") { headless = true }
  parser.on("--renderer NAME", "Rendering backend: wgpu (default) or software") { |name| renderer_name = name.downcase }
  parser.on("--screenshot FILE", "Headless only: write the rendered frame as PNG") { |path| screenshot_path = path }
  parser.on("--dump-tree FILE", "Headless only: write the accessibility tree as JSON") { |path| tree_path = path }
  parser.on("--script FILE", "Run deterministic flow actions before rendering") { |path| script_path = path }
  parser.on("--width PIXELS", "Window/viewport width (default: 640)") { |value| width = value.to_i }
  parser.on("--height PIXELS", "Window/viewport height (default: 480)") { |value| height = value.to_i }
  parser.on("--advance SECONDS", "Fast-forward spring animations by N seconds") { |value| advance_seconds = value.to_i }
  parser.on("-h", "--help", "Show this help") do
    puts parser
    exit
  end
end

if width < 1 || height < 1
  abort "width and height must be positive"
end
if advance_seconds < 0
  abort "advance must not be negative"
end

# Output-oriented scripts behave as agent/CI runs even if they forget the
# explicit flag. With no output flags, the default is a live desktop window.
headless_mode = headless || !screenshot_path.nil? || !tree_path.nil? || !script_path.nil?

renderer =
  case renderer_name
  when "wgpu"
    Crune::WgpuRenderer.new
  when "software"
    Crune::SoftwareRenderer.new
  else
    abort "unknown renderer #{renderer_name.inspect}; expected wgpu or software"
  end

if !headless_mode && !renderer.is_a?(Crune::WgpuRenderer)
  abort "windowed mode requires --renderer wgpu; use --headless for the software renderer"
end

inter_path = File.expand_path("../assets/fonts/InterVariable.ttf", __DIR__)
Crune::Fonts.register("inter", inter_path)
Crune::Fonts.default = "inter"

count = 0
count_text = nil
hint = nil

app = Crune.app("Crune Counter", width, height, renderer: renderer) do
  text "Crune Counter", id: "title", font_family: "inter", font_size: 30
  text "An agent-first GUI with real TTF rendering",
    id: "subtitle", font_family: "inter", font_size: 13, color: "#94A3B8"

  column padding: 20.0, gap: 8.0, background: "#151B26", border: "#2A3445", border_width: 1.0 do
    text "CURRENT COUNT", id: "count-caption", font_family: "inter", font_size: 11, color: "#94A3B8"
    count_text = text "0", id: "count", font_family: "inter", font_size: 44, color: "#60A5FA"
  end

  button "Increment",
    id: "increment",
    width: 180.0,
    font_family: "inter",
    font_size: 18,
    padding: 14.0,
    border: "#3B82F6",
    border_width: 1.0 do
    count += 1
    count_text.not_nil!.label = count.to_s
    hint.not_nil!.label = "Incremented to #{count}"
  end

  hint = text "Drive me with app.click(\"increment\") and app.tick",
    id: "hint", font_family: "inter", font_size: 12, color: "#64748B"
end

begin
  app.tick
  Crune::ScriptRunner.run(app, script_path.not_nil!) if script_path
  app.advance_time(advance_seconds.seconds) if advance_seconds > 0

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
    puts "window: Crune Counter (#{width}x#{height}) — close it to quit"
    app.run_windowed(title: "Crune Counter", width: width, height: height)
    puts "window closed (count: #{app.node("count").label})"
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
