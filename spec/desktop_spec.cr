require "./spec_helper"

describe Crune::Desktop do
  it "honors the headless dark-mode override" do
    previous = ENV["CRUNE_DARK_MODE"]?
    begin
      ENV["CRUNE_DARK_MODE"] = "1"
      Crune::Desktop.dark_mode?.should be_true
      Crune::Desktop.system_theme(Crune::Theme.light).should eq(Crune::Theme.dark)

      ENV["CRUNE_DARK_MODE"] = "0"
      Crune::Desktop.dark_mode?.should be_false
      Crune::Desktop.system_theme(Crune::Theme.dark).should eq(Crune::Theme.light)
    ensure
      if previous
        ENV["CRUNE_DARK_MODE"] = previous
      else
        ENV.delete("CRUNE_DARK_MODE")
      end
    end
  end

  it "reports dialog availability without opening one" do
    Crune::Desktop.file_dialog_available?.should be_a(Bool)
    Crune::Desktop.executable?("definitely-not-a-real-binary-crune").should be_false
  end
end

describe Crune::SingleInstance do
  it "acquires one lock and rejects a second instance" do
    directory = File.join(SpecSupport.output_dir, "single-instance")
    Dir.mkdir_p(directory)
    File.delete(File.join(directory, "crune-test.lock")) if File.exists?(File.join(directory, "crune-test.lock"))

    first = Crune::SingleInstance.new("crune-test", directory: directory)
    first.acquired?.should be_true

    second = Crune::SingleInstance.new("crune-test", directory: directory)
    second.acquired?.should be_false

    first.close
    third = Crune::SingleInstance.new("crune-test", directory: directory)
    third.acquired?.should be_true
    third.close
  end
end

describe "cursor API" do
  it "parses symbols and strings" do
    Crune::Cursor.parse(:pointer).should eq(Crune::Cursor::Pointer)
    Crune::Cursor.parse("hand").should eq(Crune::Cursor::Pointer)
    Crune::Cursor.parse("text").should eq(Crune::Cursor::Text)
    Crune::Cursor.parse(:ew_resize).should eq(Crune::Cursor::ResizeHorizontal)
  end

  it "derives and inherits cursors from node roles and styles" do
    Crune::Button.new("button", "OK").effective_cursor.should eq(Crune::Cursor::Pointer)
    Crune::TextInput.new("input").effective_cursor.should eq(Crune::Cursor::Text)

    parent = Crune::Box.new("parent", cursor: :crosshair)
    child = Crune::Text.new("child", "Hello")
    parent << child
    child.effective_cursor.should eq(Crune::Cursor::Crosshair)
  end

  it "gives a hand cursor to descendants of clickable nodes" do
    parent = Crune::Box.new("parent", padding: 4.0)
    parent.on_click { |_node| nil }
    label = Crune::Text.new("label", "Click me")
    parent << label

    label.effective_cursor.should eq(Crune::Cursor::Pointer)
  end

  it "stores a window icon headlessly" do
    app = Crune::App.new(Crune::Box.new(id: "root"), width: 10, height: 10, renderer: Crune::SoftwareRenderer.new)
    pixels = Crune::Pixels.solid(2, 2, Crune::Color::WHITE)
    app.window_icon = pixels
    app.window_icon.should eq(pixels)
    app.window_icon = nil
    app.window_icon.should be_nil
    app.cursor = :pointer
  end
end

describe "window visibility" do
  it "toggles hidden state and fires show/hide/reopen callbacks" do
    app = Crune::App.new(Crune::Box.new(id: "root"), width: 10, height: 10, renderer: Crune::SoftwareRenderer.new)
    events = [] of String
    app.on_hide { events << "hide" }
    app.on_show { events << "show" }
    app.on_reopen { events << "reopen" }

    app.visible?.should be_true
    app.hide
    app.hidden?.should be_true
    events.should eq(["hide"])

    app.hide
    events.should eq(["hide"])

    app.show
    app.hidden?.should be_false
    events.should eq(["hide", "show", "reopen"])

    app.show
    events.should eq(["hide", "show", "reopen"])
  end
end

describe "clipboard content" do
  it "stores text, image, and file lists headlessly" do
    app = Crune::App.new(Crune::Box.new(id: "root"), width: 10, height: 10, renderer: Crune::SoftwareRenderer.new)
    pixels = Crune::Pixels.solid(2, 2, Crune::Color.new(1, 2, 3, 255))

    app.copy_image(pixels)
    app.clipboard.should eq("")
    app.clipboard_image.should eq(pixels)
    app.clipboard_content.image?.should be_true

    app.copy_files(["/tmp/a.txt", "/tmp/b.txt"])
    app.clipboard_files.should eq(["/tmp/a.txt", "/tmp/b.txt"])
    app.clipboard_image.should be_nil

    app.clipboard = "hello"
    app.clipboard.should eq("hello")
    app.clipboard_files.should be_nil
    app.clipboard_content.text.should eq("hello")
  end
end

describe "drop events" do
  it "dispatches dropped paths to app handlers" do
    app = Crune::App.new(Crune::Box.new(id: "root"), width: 100, height: 100, renderer: Crune::SoftwareRenderer.new)
    dropped = [] of String
    app.on_drop { |paths| dropped.concat(paths) }

    app.events.enqueue(Crune::Drop.new(["/tmp/a.png", "/tmp/b.png"]))
    app.tick

    dropped.should eq(["/tmp/a.png", "/tmp/b.png"])
  end
end

describe Crune::Tray do
  it "supports mutable tooltip/menu state and in-process actions" do
    actions = [] of String
    tray = Crune::Tray.new(tooltip: "Before")
    tray.tooltip = "After"
    tray.tooltip.should eq("After")

    tray.items = [
      Crune::TrayItem.new("Copy", action: -> { actions << "copy"; nil }),
      Crune::TrayItem.new("Run", "echo run"),
    ]
    tray.items.size.should eq(2)
    tray.items[0].action.should_not be_nil
    tray.items[1].command.should eq("echo run")
    tray.visible?.should be_false
    tray.hide

    unless Crune::Tray.available?
      tray.show.should be_false
      tray.reopen.should be_false
    end
    tray.close
  end
end
