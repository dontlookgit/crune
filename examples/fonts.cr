require "option_parser"
require "../src/crune"

# Typography showcase using the bundled Inter variable font.
#
#   crystal run examples/fonts.cr
#   crystal run examples/fonts.cr -- --headless --screenshot fonts.png
#   crystal run examples/fonts.cr -- --headless --screenshot fonts.png --dump-tree fonts.json

width = 720
height = 560
screenshot_path : String? = nil
tree_path : String? = nil
headless = false
renderer_name = "wgpu"

OptionParser.parse do |parser|
  parser.banner = "Usage: crystal run examples/fonts.cr -- [options]"
  parser.on("--headless", "Render offscreen without opening a GLFW window") { headless = true }
  parser.on("--renderer NAME", "Rendering backend: wgpu (default) or software") { |name| renderer_name = name.downcase }
  parser.on("--screenshot FILE", "Headless only: write the rendered frame as PNG") { |path| screenshot_path = path }
  parser.on("--dump-tree FILE", "Headless only: write the accessibility tree as JSON") { |path| tree_path = path }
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

headless_mode = headless || !screenshot_path.nil? || !tree_path.nil?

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

font_path = File.expand_path("../assets/fonts/InterVariable.ttf", __DIR__)
inter = Crune::Fonts.register("inter", font_path)
Crune::Fonts.default = "inter"

status = Crune::Text.new(
  id: "status",
  text: "Inter Variable · FreeType 2 · antialiased alpha quads",
  font_family: "inter",
  font_size: 15,
  color: "#94A3B8",
)

title = Crune::Text.new(
  id: "title",
  text: "Real fonts, agent-friendly",
  font_family: "default",
  font_size: 36,
  color: "#F8FAFC",
)

subtitle = Crune::Text.new(
  id: "subtitle",
  text: "CPU-rasterized antialiased glyphs in the existing quad batch.",
  font_family: "inter",
  font_size: 17,
  color: "#CBD5E1",
)

specimen = Crune::Text.new(
  id: "specimen",
  text: "Aa",
  font_family: "inter",
  font_size: 92,
  color: "#60A5FA",
)

font_name = Crune::Text.new(
  id: "font-name",
  text: "#{inter.family} · #{inter.style_name} · SIL OFL 1.1",
  font_family: "inter",
  font_size: 13,
  color: "#94A3B8",
)

specimen_card = Crune::Box.new(
  id: "specimen-card",
  direction: :row,
  padding: 24.0,
  gap: 26.0,
  background: "#151B26",
  border: "#2A3445",
  border_width: 1.0,
  flex_grow: 0.0,
)
specimen_card << specimen
type_stack = Crune::Box.new(id: "type-stack", direction: :column, gap: 10.0)
type_stack << Crune::Text.new(
  id: "type-large",
  text: "Large display text",
  font_family: "inter",
  font_size: 34,
  color: "#E2E8F0",
)
type_stack << Crune::Text.new(
  id: "type-medium",
  text: "Body copy at 20 pixels",
  font_family: "inter",
  font_size: 20,
  color: "#A5B4FC",
)
type_stack << Crune::Text.new(
  id: "type-small",
  text: "Small interface label at 12 pixels",
  font_family: "inter",
  font_size: 12,
  color: "#64748B",
)
specimen_card << type_stack

paragraph = Crune::Text.new(
  id: "paragraph",
  text: "The 5×7 bitmap font remains the fallback.\nRegister any TTF or OTF and the same layout,\nevent queue, and WGSL quad pipeline render real glyphs.",
  font_family: "inter",
  font_size: 19,
  color: "#CBD5E1",
)

button = Crune::Button.new(
  id: "font-button",
  label: "Fonts are interactive",
  font_family: "inter",
  font_size: 18,
  padding: 14.0,
  width: 250.0,
  background: "#2563EB",
  foreground: "#FFFFFF",
  border: "#3B82F6",
  border_width: 1.0,
)
button.on_click do
  status.label = "Font glyph runs share the same event queue and quad renderer."
end

root = Crune::Box.new(
  id: "root",
  direction: :column,
  padding: 34.0,
  gap: 16.0,
  background: "#0B0F17",
)
root << title << subtitle << status << specimen_card << font_name << paragraph << button

app = Crune::App.new(root, width: width, height: height, renderer: renderer)
app.tick

begin
  if headless_mode
    if path = screenshot_path
      frame = app.screenshot(path)
      puts "screenshot: #{path} (#{frame.width}x#{frame.height})"
      puts "font: #{inter.family} (#{inter.path})"
    end
    if path = tree_path
      snapshot = app.dump_tree(path)
      puts "tree: #{path} (#{snapshot.root.children.size} root children)"
    end
    if screenshot_path.nil? && tree_path.nil?
      puts app.tree_snapshot.to_pretty_json
    end
  else
    puts "window: Crune Fonts (#{width}x#{height}) — close it to quit"
    app.run_windowed(title: "Crune Fonts", width: width, height: height)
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
rescue ex : Crune::FontError
  STDERR.puts "font loading failed: #{ex.message}"
  exit 1
ensure
  renderer.close
end
