require "option_parser"
require "../src/crune"

# A compact calculator using Inter and Yoga flex layout.
#
#   crystal run examples/calculator.cr
#   crystal run examples/calculator.cr -- \
#     --headless --screenshot examples/showcase/calculator.png

width = 400
height = 600
screenshot_path : String? = nil
tree_path : String? = nil
headless = false
renderer_name = "wgpu"

OptionParser.parse do |parser|
  parser.banner = "Usage: crystal run examples/calculator.cr -- [options]"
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

inter_path = File.expand_path("../assets/fonts/InterVariable.ttf", __DIR__)
Crune::Fonts.register("inter", inter_path)
Crune::Fonts.default = "inter"

current = "0"
previous = 0.0
operator : String? = nil
waiting_for_operand = true
expression = ""
has_error = false

expression_label = Crune::Text.new(
  id: "expression",
  text: "",
  font_family: "inter",
  font_size: 14,
  color: "#64748B",
)
result_label = Crune::Text.new(
  id: "result",
  text: current,
  font_family: "inter",
  font_size: 44,
  color: "#F8FAFC",
)

format_value = ->(value : Float64) : String do
  if value.nan? || value.infinite?
    "Error"
  elsif value == value.round && value.abs < 1_000_000_000_000.0
    value.to_i64.to_s
  else
    value.to_s
  end
end

refresh = -> do
  expression_label.label = expression
  result_label.label = current
  nil
end

apply = ->(left : Float64, right : Float64, op : String) : Float64 do
  case op
  when "+" then left + right
  when "−" then left - right
  when "×" then left * right
  when "÷" then right == 0.0 ? Float64::NAN : left / right
  else          right
  end
end

enter_digit = ->(digit : String) do
  if has_error || waiting_for_operand
    current = digit
    waiting_for_operand = false
    has_error = false
  elsif current.size < 16
    current = "0" if current == "0"
    current += digit
  end
  refresh.call
end

enter_decimal = -> do
  if has_error || waiting_for_operand
    current = "0."
    waiting_for_operand = false
    has_error = false
  elsif !current.includes?('.')
    current += "."
  end
  refresh.call
end

choose_operator = ->(next_operator : String) do
  unless has_error
    value = current.to_f64
    if previous_operator = operator
      unless waiting_for_operand
        value = apply.call(previous, value, previous_operator)
        previous = value
        current = format_value.call(value)
      end
    else
      previous = value
    end

    operator = next_operator
    waiting_for_operand = true
    expression = "#{format_value.call(previous)} #{next_operator}"
    refresh.call
  end
end

equals = -> do
  unless has_error
    if active_operator = operator
      right = current.to_f64
      result = apply.call(previous, right, active_operator)
      expression = "#{format_value.call(previous)} #{active_operator} #{format_value.call(right)} ="
      current = format_value.call(result)
      has_error = result.nan? || result.infinite?
      operator = nil
      waiting_for_operand = true
      refresh.call
    end
  end
end

clear = -> do
  current = "0"
  previous = 0.0
  operator = nil
  waiting_for_operand = true
  expression = ""
  has_error = false
  refresh.call
end

negate = -> do
  unless has_error
    current = format_value.call(-current.to_f64)
    refresh.call
  end
end

percent = -> do
  unless has_error
    current = format_value.call(current.to_f64 / 100.0)
    refresh.call
  end
end

make_key = ->(label : String) do
  background =
    case label
    when "+", "−", "×", "÷" then "#1E40AF"
    when "="                then "#2563EB"
    when "C"                then "#7F1D1D"
    else                         "#1B2533"
    end

  button = Crune::Button.new(
    id: "key-#{label}",
    label: label,
    font_family: "inter",
    font_size: 22,
    padding: 8.0,
    height: 56.0,
    flex_grow: 1.0,
    background: background,
    foreground: "#F8FAFC",
    border: "#334155",
    border_width: 1.0,
  )
  button.on_click do
    case label
    when "C"
      clear.call
    when "±"
      negate.call
    when "%"
      percent.call
    when "="
      equals.call
    when "+", "−", "×", "÷"
      choose_operator.call(label)
    when "."
      enter_decimal.call
    else
      enter_digit.call(label)
    end
  end
  button
end

key_rows = [
  ["C", "±", "%", "÷"],
  ["7", "8", "9", "×"],
  ["4", "5", "6", "−"],
  ["1", "2", "3", "+"],
  ["0", ".", "="],
]

root = Crune::Box.new(
  id: "root",
  direction: :column,
  padding: 20.0,
  gap: 10.0,
  background: "#0B0F17",
)

title = Crune::Text.new(
  id: "title",
  text: "Crune Calculator",
  font_family: "inter",
  font_size: 22,
  color: "#E2E8F0",
)

display = Crune::Box.new(
  id: "display",
  direction: :column,
  padding: 16.0,
  gap: 6.0,
  background: "#111827",
  border: "#334155",
  border_width: 1.0,
)
display << expression_label << result_label

root << title << display
key_rows.each_with_index do |labels, row_index|
  row = Crune::Box.new(
    id: "key-row-#{row_index}",
    direction: :row,
    gap: 8.0,
    height: 56.0,
  )
  labels.each { |label| row << make_key.call(label) }
  root << row
end

app = Crune::App.new(root, width: width, height: height, renderer: renderer)
app.tick

begin
  if headless_mode
    if path = screenshot_path
      frame = app.screenshot(path)
      puts "screenshot: #{path} (#{frame.width}x#{frame.height})"
    end
    if path = tree_path
      snapshot = app.dump_tree(path)
      puts "tree: #{path} (#{snapshot.root.children.size} root children)"
    end
    if screenshot_path.nil? && tree_path.nil?
      puts app.tree_snapshot.to_pretty_json
    end
  else
    puts "window: Crune Calculator (#{width}x#{height}) — close it to quit"
    app.run_windowed(title: "Crune Calculator", width: width, height: height)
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
