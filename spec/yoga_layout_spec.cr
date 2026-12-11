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
