require "./spec_helper"

private def layout(root : Crune::Node, width = 100, height = 50) : Crune::App
  Crune::App.new(root, width: width, height: height, renderer: Crune::SoftwareRenderer.new)
end

describe "Flexbox style options" do
  it "aligns and justifies children" do
    root = Crune::Box.new("root", direction: :row, justify_content: :center, align_items: :center)
    child = Crune::Box.new("child", width: 20.0, height: 10.0)
    root << child
    layout(root)

    child.frame.should eq(Crune::Rect.new(40.0, 20.0, 20.0, 10.0))
  end

  it "distributes space and overrides alignment per child" do
    root = Crune::Box.new("root", direction: :row, justify_content: "space_between", align_items: :start)
    a = Crune::Box.new("a", width: 10.0, height: 10.0)
    b = Crune::Box.new("b", width: 10.0, height: 10.0, align_self: :end)
    root << a << b
    layout(root)

    a.frame.should eq(Crune::Rect.new(0.0, 0.0, 10.0, 10.0))
    b.frame.should eq(Crune::Rect.new(90.0, 40.0, 10.0, 10.0))
  end

  it "clamps sizes with min and max" do
    root = Crune::Box.new("root", direction: :row, align_items: :start)
    grow = Crune::Box.new("grow", flex_grow: 1.0, max_width: 30.0, min_height: 12.0)
    root << grow
    layout(root)

    grow.frame.width.should eq(30.0)
    grow.frame.height.should eq(12.0)
  end

  it "shrinks children that opt in" do
    root = Crune::Box.new("root", direction: :row)
    fixed = Crune::Box.new("fixed", width: 80.0)
    shrink = Crune::Box.new("shrink", width: 80.0, flex_shrink: 1.0)
    root << fixed << shrink
    layout(root)

    fixed.frame.width.should eq(80.0)
    shrink.frame.width.should eq(20.0)
  end

  it "takes absolute children out of the flow and places them by insets" do
    root = Crune::Box.new("root", padding: 10.0)
    flow = Crune::Box.new("flow", height: 20.0)
    badge = Crune::Box.new("badge", position: :absolute, top: 5.0, right: 5.0, width: 8.0, height: 8.0)
    root << badge << flow
    layout(root, 100, 60)

    flow.frame.y.should eq(10.0)
    badge.frame.should eq(Crune::Rect.new(87.0, 5.0, 8.0, 8.0))
  end

  it "rejects unknown enum values" do
    expect_raises(ArgumentError, /invalid align/) { Crune::Style.new(align_items: "middle") }
    expect_raises(ArgumentError, /invalid justify/) { Crune::Style.new(justify_content: :around) }
    expect_raises(ArgumentError, /radius must not be negative/) { Crune::Style.new(radius: -1.0) }
  end

  it "emits only non-default new style fields in snapshots" do
    root = Crune::Box.new("root")
    plain = Crune::Box.new("plain")
    styled = Crune::Box.new("styled", align_items: :center, radius: 6.0, max_width: 50.0)
    root << plain << styled
    json = JSON.parse(layout(root).tree_snapshot.to_json)["root"]["children"]

    json[0]["style"].as_h.has_key?("align_items").should be_false
    json[0]["style"].as_h.has_key?("radius").should be_false
    json[1]["style"]["align_items"].should eq("center")
    json[1]["style"]["radius"].as_f.should eq(6.0)
    json[1]["style"]["max_width"].as_f.should eq(50.0)
    Crune::TreeSnapshot.from_json(layout(root).tree_snapshot.to_json).root.children[1].style.align_items.should eq("center")
  end
end

describe "Text wrapping" do
  it "wraps to the frame width and keeps measurement and painting in agreement" do
    root = Crune::Box.new("root")
    paragraph = Crune::Text.new("para", "one two three four five six", text_wrap: true)
    root << paragraph
    layout(root, 100, 200)

    lines = paragraph.text_for_render.split('\n')
    lines.size.should be > 1
    lines.each { |line| Crune::BitmapFont.width(line, 2).should be <= 100.75 }
    paragraph.frame.height.should eq(Crune::BitmapFont.height(paragraph.text_for_render, 2))
    paragraph.measure_text.should eq("one two three four five six")
  end

  it "breaks words longer than a line and keeps explicit newlines" do
    style = Crune::Style.new
    Crune::TextMetrics.wrap("abcdefghij", style, 40.0).split('\n').each do |line|
      Crune::BitmapFont.width(line, 2).should be <= 40.75
    end
    Crune::TextMetrics.wrap("a\nb", style, 400.0).should eq("a\nb")
  end
end
