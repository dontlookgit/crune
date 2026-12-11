require "./spec_helper"

private def counter_app
  count = 0
  root = Crune::Box.new(id: "root", direction: :column, padding: 10.0, gap: 4.0)
  count_text = Crune::Text.new(id: "count", text: "0")
  button = Crune::Button.new(id: "increment", label: "Increment")
  root << count_text << button

  button.on_click do
    count += 1
    count_text.label = count.to_s
  end

  {Crune::App.new(root, width: 320, height: 200), -> { count }}
end

describe Crune::App do
  it "queues scripted clicks and applies them on tick" do
    app, count = counter_app

    app.click("increment")
    count.call.should eq(0)
    app.events.size.should eq(1)

    app.tick

    count.call.should eq(1)
    app.events.empty?.should be_true
    app.node("count").label.should eq("1")
    app.node("increment").state.focused.should be_true
    app.node("increment").state.pressed.should be_false
    app.tree_snapshot.root.children[0].label.should eq("1")
  end

  it "supports zero-argument and node-argument click handlers" do
    root = Crune::Box.new(id: "root")
    button = Crune::Button.new(id: "button", label: "Go")
    root << button
    app = Crune::App.new(root)
    clicked_id = ""

    button.on_click { |node| clicked_id = node.id }
    app.click("button")
    app.tick
    clicked_id.should eq("button")

    clicks = 0
    button.on_click { clicks += 1 }
    app.click("button")
    app.tick
    clicks.should eq(1)
  end

  it "handles multiple clicks in FIFO order" do
    app, count = counter_app

    app.click("increment")
    app.click("increment")
    app.click("increment")
    app.tick

    count.call.should eq(3)
    app.node("count").label.should eq("3")
  end

  it "routes hover state through the event queue" do
    app, _ = counter_app

    app.hover("increment")
    app.node("increment").hovered?.should be_false
    app.tick
    app.node("increment").hovered?.should be_true

    app.hover("count")
    app.tick
    app.node("increment").hovered?.should be_false
    app.node("count").hovered?.should be_true
  end

  it "activates a focused button with a key press" do
    app, count = counter_app

    app.click("increment")
    app.tick
    count.call.should eq(1)

    app.key_press("Enter")
    app.tick
    count.call.should eq(2)
  end

  it "can target key events at a specific node" do
    app, count = counter_app

    app.key_press(" ", node_id: "increment")
    app.tick
    count.call.should eq(1)
  end

  it "rejects unknown node ids immediately" do
    app, _ = counter_app

    expect_raises(Crune::NodeNotFoundError, /missing/) do
      app.click("missing")
    end
  end

  it "rejects duplicate node ids" do
    root = Crune::Box.new(id: "root")
    root << Crune::Text.new("same", "one")
    root << Crune::Text.new("same", "two")

    expect_raises(Crune::DuplicateNodeIdError) do
      Crune::App.new(root)
    end
  end

  it "can focus a node directly" do
    app, _ = counter_app

    app.focus("count")
    app.node("count").focused?.should be_true
    app.node("increment").focused?.should be_false
  end

  it "hit-tests interactive nodes for native pointer input" do
    app, _ = counter_app
    frame = app.node("increment").frame
    target = app.hit_test(frame.x + frame.width / 2.0, frame.y + frame.height / 2.0, interactive_only: true)

    target.try(&.id).should eq("increment")
    app.hit_test(2.0, 2.0, interactive_only: true).should be_nil
  end

  it "clears hover with a nil hover event" do
    app, _ = counter_app
    app.hover("increment")
    app.tick
    app.node("increment").hovered?.should be_true

    app.events.enqueue(Crune::Hover.new(nil))
    app.tick
    app.node("increment").hovered?.should be_false
  end

  it "updates the viewport and layout on resize" do
    app, _ = counter_app
    app.resize_to(500, 300)

    app.width.should eq(500)
    app.height.should eq(300)
    app.viewport.width.should eq(500.0)
    app.node("root").frame.should eq(Crune::Rect.new(0.0, 0.0, 500.0, 300.0))
  end

  it "applies queued pointer presses on tick and releases them" do
    app, count = counter_app
    button = app.node("increment")

    app.events.enqueue(Crune::Press.new("increment"))
    button.state.pressed.should be_false
    app.tick
    button.state.pressed.should be_true
    app.tree_snapshot.root.children[1].state.pressed.should be_true

    app.events.enqueue(Crune::Press.new)
    app.events.enqueue(Crune::Click.new("increment"))
    app.tick
    button.state.pressed.should be_false
    count.call.should eq(1)
  end

  it "maps held GLFW keys to repeated key presses except activation keys" do
    press = Crune::GlfwWindow::PRESS
    repeat = Crune::GlfwWindow::REPEAT
    release = Crune::GlfwWindow::RELEASE

    held_backspace = Crune::App.key_press_for(Crune::GlfwKeyEvent.new(LibGLFW::KEY_BACKSPACE, 0, repeat, 0))
    held_backspace.try(&.key).should eq("Backspace")
    Crune::App.key_press_for(Crune::GlfwKeyEvent.new(LibGLFW::KEY_LEFT, 0, repeat, LibGLFW::MOD_SHIFT))
      .try(&.modifiers).should eq(["shift"])

    Crune::App.key_press_for(Crune::GlfwKeyEvent.new(LibGLFW::KEY_ENTER, 0, press, 0)).try(&.key).should eq("Enter")
    Crune::App.key_press_for(Crune::GlfwKeyEvent.new(LibGLFW::KEY_ENTER, 0, repeat, 0)).should be_nil
    Crune::App.key_press_for(Crune::GlfwKeyEvent.new(LibGLFW::KEY_SPACE, 0, repeat, 0)).should be_nil
    Crune::App.key_press_for(Crune::GlfwKeyEvent.new(LibGLFW::KEY_BACKSPACE, 0, release, 0)).should be_nil
  end
end
