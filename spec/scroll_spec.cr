require "./spec_helper"

private def scroll_app(viewport_width = 200, viewport_height = 160)
  root = Crune::Box.new(id: "root", direction: :column, padding: 10.0, background: "#000000")
  scroll = Crune::ScrollView.new(
    "list",
    height: 60.0,
    gap: 5.0,
    background: "#111111",
    border: "#333333",
    border_width: 1.0,
  )
  items = [] of Crune::Box
  4.times do |index|
    item = Crune::Box.new(
      "item-#{index}",
      height: 30.0,
      background: index == 0 ? "#FF0000" : index == 1 ? "#00FF00" : index == 2 ? "#0000FF" : "#FFFF00",
    )
    items << item
    scroll << item
  end
  root << scroll
  app = Crune::App.new(root, width: viewport_width, height: viewport_height, renderer: Crune::SoftwareRenderer.new)
  {app, scroll, items}
end

describe Crune::ScrollView do
  it "computes content extents and clamps vertical offsets" do
    app, scroll, items = scroll_app
    app.layout!

    # Four 30px items, three 5px gaps, and a 1px border on each side.
    scroll.content_height.should eq(137.0)
    scroll.content_width.should eq(180.0)
    scroll.max_scroll_y.should eq(77.0)

    app.scroll("list", 1_000.0)
    app.tick
    scroll.scroll_offset_y.should eq(77.0)
    items.first.frame.y.should eq(-66.0)

    app.scroll("list", -1_000.0)
    app.tick
    scroll.scroll_offset_y.should eq(0.0)
    items.first.frame.y.should eq(11.0)
  end

  it "clamps horizontal offsets independently" do
    root = Crune::Box.new(id: "root", padding: 0.0, background: "#000000")
    scroll = Crune::ScrollView.new("strip", direction: :row, width: 100.0, height: 40.0, gap: 5.0)
    items = [] of Crune::Box
    3.times do |index|
      item = Crune::Box.new("item-#{index}", width: 80.0, height: 40.0, background: "#FFFFFF")
      items << item
      scroll << item
    end
    root << scroll
    app = Crune::App.new(root, width: 160, height: 80, renderer: Crune::SoftwareRenderer.new)

    scroll.content_width.should eq(250.0)
    scroll.max_scroll_x.should eq(150.0)

    app.scroll("strip", 0.0, 999.0)
    app.tick
    scroll.scroll_offset_x.should eq(150.0)
    scroll.scroll_offset_y.should eq(0.0)
    items.first.frame.x.should eq(-150.0)
  end

  it "clips descendant paint and hit testing to the scroll viewport" do
    app, scroll, _items = scroll_app(200, 120)
    frame = app.render

    scroll.frame.should eq(Crune::Rect.new(10.0, 10.0, 180.0, 60.0))
    scroll.children.first.clip.should eq(Crune::Rect.new(11.0, 11.0, 178.0, 58.0))
    frame.pixel(10, 10).should eq(Crune::Color.new(0x33, 0x33, 0x33))
    frame.pixel(20, 20).should eq(Crune::Color.new(0xFF, 0x00, 0x00))
    frame.pixel(20, 55).should eq(Crune::Color.new(0x00, 0xFF, 0x00))
    frame.pixel(20, 90).should eq(Crune::Color.new(0x00, 0x00, 0x00))

    app.hit_test(20, 20, interactive_only: false).try(&.id).should eq("item-0")
    app.hit_test(20, 90, interactive_only: false).try(&.id).should eq("root")
    app.hit_test(20, 90, interactive_only: true).should be_nil

    app.scroll("list", 70.0)
    app.tick

    scrolled = app.render
    scrolled.pixel(20, 20).should eq(Crune::Color.new(0x00, 0x00, 0xFF))
    scrolled.pixel(20, 90).should eq(Crune::Color.new(0x00, 0x00, 0x00))
    app.hit_test(20, 20).try(&.id).should eq("item-2")
  end

  it "stores scroll and clip metadata in the tree snapshot" do
    app, scroll, _items = scroll_app
    app.scroll("list", 25.0)
    app.tick
    json = JSON.parse(app.tree_snapshot.to_json)
    scroll_json = json["root"]["children"][0]

    scroll_json["role"].should eq("scroll_view")
    scroll_json["scroll_offset_y"].as_f.should eq(25.0)
    scroll_json["content_height"].as_f.should eq(137.0)
    scroll_json["clip"]["width"].as_f.should eq(200.0)
    scroll_json["children"][0]["clip"]["height"].as_f.should eq(58.0)
  end

  it "rejects scrolling non-scrollable nodes and unknown ids" do
    app, _scroll, _items = scroll_app

    expect_raises(ArgumentError, /not scrollable/) { app.scroll("root", 10.0) }
    expect_raises(Crune::NodeNotFoundError) { app.scroll("missing", 10.0) }
  end

  it "includes trailing child margins in content extents" do
    root = Crune::Box.new(id: "root", background: "#000000")
    scroll = Crune::ScrollView.new("list", height: 40.0)
    2.times { |index| scroll << Crune::Box.new("item-#{index}", height: 30.0, margin: 5.0) }
    root << scroll
    app = Crune::App.new(root, width: 100, height: 100, renderer: Crune::SoftwareRenderer.new)

    # 5 + 30 + 5 | 5 + 30 + 5: Yoga does not collapse margins.
    scroll.children.last.frame.bottom.should eq(75.0)
    scroll.content_height.should eq(80.0)
    scroll.max_scroll_y.should eq(40.0)

    app.scroll("list", 1_000.0)
    app.tick
    scroll.scroll_offset_y.should eq(40.0)
  end

  it "resets an empty scroll view to zero offsets" do
    scroll = Crune::ScrollView.new("empty", height: 20.0, scroll_y: 50.0)
    app = Crune::App.new(Crune::Box.new("root").tap { |root| root << scroll }, width: 80, height: 60)

    scroll.scroll_offset_y.should eq(0.0)
    scroll.content_height.should eq(scroll.frame.height)
  end
end
