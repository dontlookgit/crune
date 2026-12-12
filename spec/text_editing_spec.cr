require "./spec_helper"

private def editing_app(**input_options)
  root = Crune::Box.new(id: "root", direction: :column, padding: 10.0, gap: 8.0, background: "#000000")
  options = {
    value:      "hello",
    background: "#111111",
    foreground: "#FFFFFF",
    padding:    6.0,
  }.merge(input_options)
  input = Crune::TextInput.new("field", "Type", **options)
  root << input
  app = Crune::App.new(root, width: 320, height: 240, renderer: Crune::SoftwareRenderer.new)
  {app, input}
end

describe "text editing extensions" do
  it "supports multiline values and line-aware caret movement" do
    app, input = editing_app(multiline: true)
    app.focus("field")
    app.type_text("field", "\ncd")
    app.tick

    input.value.should eq("hello\ncd")
    input.cursor_index.should eq(8)
    input.measure_text.should_not contain("\n")

    input.move_cursor_up
    input.cursor_index.should eq(2)
    input.move_cursor_down
    input.cursor_index.should eq(8)
    input.move_home
    input.cursor_index.should eq(6)
    input.move_home(document: true)
    input.cursor_index.should eq(0)
  end

  it "inserts newlines on Enter and submits with Ctrl+Enter in a textarea" do
    submitted = nil
    app, input = editing_app(multiline: true)
    input.on_submit { |value| submitted = value }
    app.focus("field")

    app.key_press("Enter")
    app.tick
    input.value.should eq("hello\n")

    app.key_press("Enter", ["control"])
    app.tick
    submitted.should eq("hello\n")
  end

  it "renders secure values as bullets while keeping the real value" do
    _app, input = editing_app(secure: true)
    input.value = "secret"

    input.text_for_render.should eq("••••••")
    input.input_value.should eq("secret")
    input.select_all
    input.selected_text.should eq("secret")
  end

  it "redacts secure values from public tree snapshots" do
    app, input = editing_app(secure: true)
    input.value = "secret"

    json = JSON.parse(app.tree_snapshot.to_json)["root"]["children"][0]
    json["value"].should eq("••••••")
  end

  it "replaces a selection in one undoable edit" do
    app, input = editing_app
    app.focus("field")
    input.select_range(1, 4)
    input.selected_text.should eq("ell")

    input.insert_text("X")
    input.value.should eq("hXo")
    input.cursor_index.should eq(2)
    input.selection?.should be_false

    input.undo
    input.value.should eq("hello")
    input.redo
    input.value.should eq("hXo")
  end

  it "extends selection with Shift and copies only the selected range" do
    app, input = editing_app
    app.focus("field")
    app.key_press("Home")
    app.key_press("Right", ["Shift"])
    app.tick

    input.selected_text.should eq("h")
    input.decorations(input.frame, 1.0).should_not be_empty

    app.key_press("c", ["control"])
    app.tick
    app.clipboard.should eq("h")
  end

  it "copies the real secure value, not the mask" do
    app, input = editing_app(secure: true)
    input.value = "hunter2"
    app.focus("field")
    input.select_all

    app.key_press("c", ["control"])
    app.tick
    app.clipboard.should eq("hunter2")
  end

  it "does not copy an unselected secure value" do
    app, input = editing_app(secure: true)
    input.value = "hunter2"
    app.focus("field")

    app.key_press("c", ["control"])
    app.tick
    app.clipboard.should eq("")
  end

  it "undoes and redoes typing through keyboard shortcuts" do
    app, input = editing_app
    app.focus("field")
    app.type_text("field", "X")
    app.tick
    input.value.should eq("helloX")

    app.key_press("z", ["control"])
    app.tick
    input.value.should eq("hello")

    app.key_press("z", ["control", "shift"])
    app.tick
    input.value.should eq("helloX")
  end

  it "exposes a public clipboard API" do
    app, _input = editing_app
    app.clipboard.should eq("")
    app.clipboard = "shared"
    app.clipboard.should eq("shared")
  end

  it "accepts IME commits through the event queue" do
    app, input = editing_app
    app.focus("field")
    input.value = ""

    app.ime_preedit("にほん")
    app.tick
    input.preedit.should eq("にほん")

    app.ime_commit("日本")
    app.tick
    input.preedit.should eq("")
    input.value.should eq("日本")
  end

  it "builds a multiline TextArea with a minimum height" do
    root = Crune::Box.new(id: "root", direction: :column, padding: 0.0, background: "#000000")
    area = Crune::TextArea.new("notes", "Notes", min_lines: 4)
    root << area
    textarea_app = Crune::App.new(root, width: 320, height: 240, renderer: Crune::SoftwareRenderer.new)
    textarea_app.layout!

    area.multiline?.should be_true
    area.frame.height.should be >= Crune::TextMetrics.line_height(area.style) * 4.0
  end

  it "fires focus and blur callbacks once per transition" do
    app, input = editing_app
    other = Crune::Button.new("other", "Other")
    input.parent.not_nil!.add(other)
    app.layout!

    events = [] of String
    input.on_focus { events << "focus" }
    input.on_blur { events << "blur" }

    app.focus("field")
    events.should eq(["focus"])

    app.focus("field")
    events.should eq(["focus"])

    app.focus("other")
    events.should eq(["focus", "blur"])
  end

  it "selects text by dragging the pointer" do
    root = Crune::Box.new(id: "root", direction: :column, padding: 0.0, background: "#000000")
    input = Crune::TextInput.new(
      "field",
      value: "hello",
      width: 200.0,
      height: 40.0,
      padding: 10.0,
      border_width: 1.0,
      font_scale: 2,
    )
    root << input
    app = Crune::App.new(root, width: 220, height: 60, renderer: Crune::SoftwareRenderer.new)
    app.layout!

    inset = input.style.content_inset
    y = input.frame.y + inset + 4.0
    app.pointer_down(input.frame.x + inset + 13.0, y)
    app.pointer_move(input.frame.x + inset + 49.0, y)
    app.pointer_up(input.frame.x + inset + 49.0, y)
    app.tick

    input.selected_text.should eq("ell")
    input.focused?.should be_true
  end

  it "maps pointer clicks to character indices across bitmap lines" do
    root = Crune::Box.new(id: "root", direction: :column, padding: 0.0, background: "#000000")
    input = Crune::TextInput.new(
      "field",
      value: "a\nb\nc",
      multiline: true,
      width: 200.0,
      height: 100.0,
      padding: 10.0,
      border_width: 1.0,
      font_scale: 2,
    )
    root << input
    app = Crune::App.new(root, width: 220, height: 140, renderer: Crune::SoftwareRenderer.new)
    app.layout!

    inset = input.style.content_inset
    x = input.frame.x + inset + 0.5
    # Bitmap lines advance by 8*font_scale = 16px; y=30 is inside the second
    # line, not the third.
    input.index_at(x, input.frame.y + inset + 30.0).should eq(2)
  end

  it "deletes a selection with Backspace" do
    app, input = editing_app
    app.focus("field")
    input.select_range(0, 2)
    app.key_press("Backspace")
    app.tick
    input.value.should eq("llo")
  end
end
