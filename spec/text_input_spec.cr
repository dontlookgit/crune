require "./spec_helper"

private def input_app
  root = Crune::Box.new(id: "root", direction: :column, padding: 10.0, gap: 8.0, background: "#000000")
  input = Crune::TextInput.new(
    "name",
    "Type your name",
    value: "hello",
    background: "#111111",
    foreground: "#FFFFFF",
    border: "#555555",
    padding: 6.0,
  )
  second = Crune::TextInput.new("notes", "Notes", background: "#111111", foreground: "#FFFFFF", padding: 6.0)
  button = Crune::Button.new("save", "Save", height: 32.0)
  root << input << second << button
  app = Crune::App.new(root, width: 320, height: 240, renderer: Crune::SoftwareRenderer.new)
  {app, input, second, button}
end

describe Crune::TextInput do
  it "focuses on click and supports character entry, cursor movement, and deletion" do
    app, input, _second, _button = input_app

    app.click("name")
    app.tick
    app.focused_node_id.should eq("name")
    input.state.focused.should be_true

    app.type_text("name", " world")
    app.tick
    input.value.should eq("hello world")
    input.cursor_index.should eq(11)

    app.key_press("Left")
    app.tick
    input.cursor_index.should eq(10)

    app.key_press("Backspace")
    app.tick
    input.value.should eq("hello word")
    input.cursor_index.should eq(9)

    app.key_press("Home")
    app.tick
    input.cursor_index.should eq(0)

    app.key_press("Delete")
    app.tick
    input.value.should eq("ello word")

    app.key_press("End")
    app.tick
    input.cursor_index.should eq(9)

    app.key_press("Right")
    app.tick
    input.cursor_index.should eq(9)
  end

  it "shows the placeholder only for an empty value and serializes value/focus" do
    app, input, _second, _button = input_app
    app.click("name")
    app.tick
    app.type_text("name", "\n\r") # Newlines are ignored.
    app.tick
    input.value.should eq("hello")
    input.text_for_render.should eq("hello")

    app.node("name").as(Crune::TextInput).value = ""
    app.tick
    input.text_for_render.should eq("Type your name")
    input.text_color_for_render.should_not eq(input.style.foreground)

    json = JSON.parse(app.tree_snapshot.to_json)["root"]["children"][0]
    json["role"].should eq("text_input")
    json["label"].should eq("Type your name")
    json["value"].should eq("")
    json["state"]["focused"].as_bool.should be_true
  end

  it "auto-focuses on scripted typing and rejects non-input targets" do
    app, input, _second, _button = input_app

    app.type_text("name", "Ada")
    app.tick
    input.value.should eq("helloAda")
    app.focused_node_id.should eq("name")

    expect_raises(ArgumentError, /not a text input/) { app.type_text("save", "x") }
    expect_raises(Crune::NodeNotFoundError) { app.type_text("missing", "x") }
  end

  it "cycles focus with Tab and Shift+Tab" do
    app, input, second, button = input_app
    events = [] of Crune::KeyPress
    app.on_key { |event| events << event }

    app.focus("name")
    app.key_press("Tab")
    app.tick
    app.focused_node_id.should eq("notes")
    second.state.focused.should be_true

    app.key_press("Tab")
    app.tick
    app.focused_node_id.should eq("save")
    button.state.focused.should be_true

    app.key_press("Tab")
    app.tick
    app.focused_node_id.should eq("name")
    input.state.focused.should be_true

    app.key_press("Tab", ["Shift"])
    app.tick
    app.focused_node_id.should eq("save")

    events.map(&.key).should eq(["Tab", "Tab", "Tab", "Tab"])
  end

  it "copies and pastes through headless Ctrl/Cmd clipboard shortcuts" do
    app, input, second, _button = input_app

    app.focus("name")
    app.key_press("c", ["control"])
    app.tick
    app.focus("notes")
    app.key_press("v", ["control"])
    app.tick
    second.value.should eq("hello")
    second.cursor_index.should eq(5)

    input.value = "Cmd copy"
    app.focus("name")
    app.key_press("c", ["Meta"])
    app.tick
    app.focus("notes")
    app.key_press("v", ["Cmd"])
    app.tick
    second.value.should eq("helloCmd copy")
  end

  it "blinks the caret from the deterministic clock" do
    app, input, _second, _button = input_app
    app.focus("name")

    input.cursor_visible?.should be_true
    input.caret_rect(1.0).should_not be_nil

    app.advance_time(500.milliseconds)
    input.cursor_visible?.should be_false
    input.caret_rect(1.0).should be_nil

    app.advance_time(500.milliseconds)
    input.cursor_visible?.should be_true
    input.caret_rect(1.0).should_not be_nil
  end

  it "places the caret after the typed prefix and scales it for HiDPI" do
    app, input, _second, _button = input_app
    app.focus("name")

    start = input.caret_rect(1.0).not_nil!
    input.insert_text("!!")
    moved = input.caret_rect(1.0).not_nil!
    scaled = input.caret_rect(2.0).not_nil!

    moved.x.should be > start.x
    scaled.x.should be >= moved.x * 2.0
    scaled.width.should be > moved.width
  end

  it "renders text and a caret through the software renderer" do
    app, input, _second, _button = input_app
    app.focus("name")
    frame = app.render
    frame_node = input.frame

    non_background = 0
    (frame_node.y.to_i...(frame_node.y + frame_node.height).to_i).each do |y|
      (frame_node.x.to_i...(frame_node.x + frame_node.width).to_i).each do |x|
        pixel = frame.pixel(x, y)
        non_background += 1 unless pixel.r == 0x11_u8 && pixel.g == 0x11_u8 && pixel.b == 0x11_u8
      end
    end
    non_background.should be > 0
  end

  it "keeps an auto-sized input's frame stable while typing" do
    root = Crune::Box.new(id: "root", direction: :row, background: "#000000")
    input = Crune::TextInput.new("query", "Search", padding: 6.0)
    root << input
    app = Crune::App.new(root, width: 640, height: 80, renderer: Crune::SoftwareRenderer.new)

    initial = input.frame
    initial.width.should be > 0.0

    app.type_text("query", "a much longer value than the sizing sample")
    app.tick
    input.frame.should eq(initial)
  end

  it "positions the caret inside the border and padding" do
    app, input, _second, _button = input_app
    app.focus("name")
    input.value = ""

    caret = input.caret_rect(1.0).not_nil!
    caret.x.should eq(input.frame.x + input.style.padding + input.style.border_width)
  end
end
