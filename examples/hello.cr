require "option_parser"
require "../src/crune"

# Crune demo: a desktop counter by default, or a headless agent target.
#
# Windowed:
#   crystal run examples/hello.cr
#
# Headless:
#   crystal run examples/hello.cr -- \
#     --headless --screenshot frame.png --dump-tree tree.json

width = 640
height = 480
screenshot_path : String? = nil
tree_path : String? = nil
clicks = [] of String
advance_seconds = 0
headless = false
renderer_name = "wgpu"

OptionParser.parse do |parser|
  parser.banner = "Usage: crystal run examples/hello.cr -- [options]"
  parser.on("--headless", "Render offscreen without opening a GLFW window") { headless = true }
  parser.on("--renderer NAME", "Rendering backend: wgpu (default) or software") { |name| renderer_name = name.downcase }
  parser.on("--screenshot FILE", "Headless only: write the rendered frame as PNG") { |path| screenshot_path = path }
  parser.on("--dump-tree FILE", "Headless only: write the accessibility tree as JSON") { |path| tree_path = path }
  parser.on("--width PIXELS", "Window/viewport width (default: 640)") { |value| width = value.to_i }
  parser.on("--height PIXELS", "Window/viewport height (default: 480)") { |value| height = value.to_i }
  parser.on("--click NODE_ID", "Script a click before rendering (repeatable)") { |value| clicks << value }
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
headless_mode = headless || !screenshot_path.nil? || !tree_path.nil?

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

title = Crune::Text.new(
  id: "title",
  text: "Crune Counter",
  font_family: "inter",
  font_size: 30,
  color: "#F8FAFC",
)

subtitle = Crune::Text.new(
  id: "subtitle",
  text: "An agent-first GUI with real TTF rendering",
  font_family: "inter",
  font_size: 13,
  color: "#94A3B8",
)

count_caption = Crune::Text.new(
  id: "count-caption",
  text: "CURRENT COUNT",
  font_family: "inter",
  font_size: 11,
  color: "#94A3B8",
)

count_value = Crune::Text.new(
  id: "count",
  text: "0",
  font_family: "inter",
  font_size: 44,
  color: "#60A5FA",
)

count_card = Crune::Box.new(
  id: "count-card",
  direction: :column,
  padding: 20.0,
  gap: 8.0,
  background: "#151B26",
  border: "#2A3445",
  border_width: 1.0,
)
count_card << count_caption << count_value

increment = Crune::Button.new(
  id: "increment",
  label: "Increment",
  width: 180.0,
  font_family: "inter",
  font_size: 18,
  padding: 14.0,
  background: "#2563EB",
  foreground: "#FFFFFF",
  border: "#3B82F6",
  border_width: 1.0,
)

hint = Crune::Text.new(
  id: "hint",
  text: "Drive me with app.click(\"increment\") and app.tick",
  font_family: "inter",
  font_size: 12,
  color: "#64748B",
)

root = Crune::Box.new(
  id: "root",
  direction: :column,
  padding: 36.0,
  gap: 18.0,
  background: "#0B0F17",
)
root << title << subtitle << count_card << increment << hint

increment.on_click do
  count += 1
  count_value.label = count.to_s
end

app = Crune::App.new(root, width: width, height: height, renderer: renderer)
clicks.each { |node_id| app.click(node_id) }
app.tick
app.advance_time(advance_seconds.seconds) if advance_seconds > 0

begin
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
