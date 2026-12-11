require "./spec_helper"

describe Crune::YogaLayoutEngine do
  it "is the default layout engine" do
    app = Crune::App.new(Crune::Box.new(id: "root"), width: 100, height: 100)
    app.layout_engine.should be_a(Crune::YogaLayoutEngine)
  end

  it "honors flex_grow on the main axis" do
    root = Crune::Box.new(id: "root", direction: :column)
    first = Crune::Box.new(id: "first", height: 20.0, flex_grow: 1.0)
    second = Crune::Box.new(id: "second", height: 20.0, flex_grow: 1.0)
    root << first << second

    Crune::App.new(root, width: 100, height: 100)

    first.frame.should eq(Crune::Rect.new(0.0, 0.0, 100.0, 50.0))
    second.frame.should eq(Crune::Rect.new(0.0, 50.0, 100.0, 50.0))
  end

  it "insets children by border width as well as padding" do
    root = Crune::Box.new(id: "root", direction: :column)
    card = Crune::Box.new(id: "card", width: 60.0, height: 40.0, padding: 2.0, border: "#FFFFFF", border_width: 4.0)
    child = Crune::Box.new(id: "child", height: 10.0)
    card << child
    root << card

    Crune::App.new(root, width: 100, height: 100, renderer: Crune::SoftwareRenderer.new)

    child.frame.should eq(Crune::Rect.new(6.0, 6.0, 48.0, 10.0))
    child.clip.should eq(Crune::Rect.new(4.0, 4.0, 52.0, 32.0))
  end

  it "honors margins alongside padding" do
    root = Crune::Box.new(id: "root", direction: :column, padding: 10.0)
    child = Crune::Box.new(id: "child", width: 50.0, height: 20.0, margin: 5.0)
    root << child

    Crune::App.new(root, width: 100, height: 100)

    child.frame.should eq(Crune::Rect.new(15.0, 15.0, 50.0, 20.0))
  end

  it "can lay out the same tree repeatedly with stable geometry" do
    root = Crune::Box.new(id: "root", direction: :row, padding: 8.0, gap: 4.0)
    root << Crune::Text.new("text", "Hello", font_scale: 2)
    root << Crune::Button.new("button", "Go", width: 80.0, height: 30.0)
    app = Crune::App.new(root, width: 240, height: 120)

    100.times { app.layout! }

    app.node("text").frame.should eq(Crune::Rect.new(8.0, 8.0, 58.0, 104.0))
    app.node("button").frame.should eq(Crune::Rect.new(70.0, 8.0, 80.0, 30.0))
  end
end
