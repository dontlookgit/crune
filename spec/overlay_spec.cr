require "./spec_helper"

private def paint_clickable(id : String, color : String, z : Int32, **style)
  options = {
    width:      40.0,
    height:     40.0,
    background: color,
    z_index:    z,
    position:   Crune::Position::Absolute,
    top:        0.0,
    left:       0.0,
  }.merge(style)
  box = Crune::Box.new(id, **options)
  box.on_click { |_node| nil }
  box
end

describe "z-order and overlays" do
  it "draws and hit-tests higher z-index siblings last" do
    root = Crune::Box.new(id: "root", direction: :column, padding: 0.0, background: "#000000")
    high = paint_clickable("high", "#0000FF", 10)
    low = paint_clickable("low", "#FF0000", 0)
    root << high << low

    app = Crune::App.new(root, width: 40, height: 40, renderer: Crune::SoftwareRenderer.new)
    frame = app.render

    frame.pixel(10, 10).should eq(Crune::Color.new(0, 0, 255))
    app.hit_test(10.0, 10.0, interactive_only: true).should be(high)
  end

  it "skips invisible nodes and their subtrees" do
    root = Crune::Box.new(id: "root", direction: :column, padding: 0.0, background: "#000000")
    hidden = paint_clickable("hidden", "#FF0000", 5)
    hidden.visible = false
    root << hidden

    app = Crune::App.new(root, width: 40, height: 40, renderer: Crune::SoftwareRenderer.new)
    frame = app.render

    frame.pixel(10, 10).should eq(Crune::Color.new(0, 0, 0))
    app.hit_test(10.0, 10.0, interactive_only: true).should be_nil
  end

  it "does not tab into hidden subtrees" do
    root = Crune::Box.new(id: "root", direction: :column, padding: 0.0, background: "#000000")
    visible = Crune::Button.new("visible", "Visible")
    popup = Crune::Popup.new("popup")
    hidden = Crune::Button.new("hidden", "Hidden")
    popup << hidden
    root << visible << popup

    app = Crune::App.new(root, width: 200, height: 120, renderer: Crune::SoftwareRenderer.new)
    popup.close
    hidden.visible_in_tree?.should be_false
    hidden.focusable?.should be_false

    app.focus("visible")
    app.key_press("Tab")
    app.tick
    app.focused_node_id.should eq("visible")

    popup.open(visible)
    app.tick
    hidden.visible_in_tree?.should be_true
    hidden.focusable?.should be_true
  end
end

describe Crune::Popup do
  it "anchors to a node and positions below it" do
    root = Crune::Box.new(id: "root", direction: :column, padding: 0.0, background: "#000000")
    button = Crune::Button.new("trigger", "Open", width: 100.0, height: 30.0)
    popup = Crune::Popup.new("menu", width: 80.0, height: 50.0, gap: 4.0)
    root << button << popup

    app = Crune::App.new(root, width: 300, height: 200, renderer: Crune::SoftwareRenderer.new)
    popup.open(button)
    app.layout!

    popup.frame.x.should eq(0.0)
    popup.frame.y.should eq(34.0)
    popup.frame.width.should eq(80.0)
    popup.frame.height.should eq(50.0)
    popup.visible.should be_true
  end

  it "opens at a context-menu point and clamps inside the root" do
    root = Crune::Box.new(id: "root", direction: :column, padding: 0.0, background: "#000000")
    popup = Crune::Popup.new("menu", width: 80.0, height: 50.0)
    root << popup

    app = Crune::App.new(root, width: 100, height: 100, renderer: Crune::SoftwareRenderer.new)
    popup.open_at(50.0, 60.0)
    app.layout!
    popup.frame.x.should eq(20.0)
    popup.frame.y.should eq(50.0)

    popup.open_at(10.0, 10.0)
    app.layout!
    popup.frame.x.should eq(10.0)
    popup.frame.y.should eq(10.0)
  end

  it "runs menu item actions and closes" do
    root = Crune::Box.new(id: "root", direction: :column, padding: 0.0, background: "#000000")
    selected = nil
    menu = Crune::Menu.new("menu", [
      Crune::MenuItem.new("Copy"),
      Crune::MenuItem.new("Paste", disabled: true),
      Crune::MenuItem.new("Delete"),
    ])
    menu.on_select { |index, item| selected = {index, item.label} }
    root << menu

    app = Crune::App.new(root, width: 300, height: 200, renderer: Crune::SoftwareRenderer.new)
    menu.open_at(10.0, 10.0)
    app.tick

    selected.should be_nil
    app.click("menu-item-0")
    app.tick
    selected.should eq({0, "Copy"})
    menu.visible.should be_false
  end
end

describe Crune::Modal do
  it "opens, closes on backdrop, and absorbs panel clicks" do
    root = Crune::Box.new(id: "root", direction: :column, padding: 0.0, background: "#000000")
    modal = Crune::Modal.new("dialog", width: 200.0, height: 120.0)
    modal.panel << Crune::Text.new("body", "Hello")
    root << modal

    app = Crune::App.new(root, width: 400, height: 300, renderer: Crune::SoftwareRenderer.new)
    modal.visible.should be_false

    modal.open
    app.layout!
    modal.visible.should be_true

    panel_center = modal.panel.frame
    target = app.hit_test(panel_center.x + 5.0, panel_center.y + 5.0, interactive_only: true)
    target.should be(modal.panel)

    closed = false
    modal.on_close { closed = true }
    app.click("dialog")
    app.tick
    modal.visible.should be_false
    closed.should be_true
  end

  it "drops focus when a modal hides its subtree" do
    root = Crune::Box.new(id: "root", direction: :column, padding: 0.0, background: "#000000")
    modal = Crune::Modal.new("dialog", width: 240.0, height: 140.0)
    input = Crune::TextInput.new("dialog-field", value: "hi")
    modal.panel << input
    root << modal

    app = Crune::App.new(root, width: 400, height: 300, renderer: Crune::SoftwareRenderer.new)
    modal.open
    app.layout!
    blurred = false
    input.on_blur { blurred = true }
    app.focus("dialog-field")
    input.focused?.should be_true

    modal.close
    app.tick
    app.focused_node_id.should be_nil
    input.focused?.should be_false
    blurred.should be_true
  end
end

describe Crune::ScrollView do
  it "sticks to the bottom and can scroll back up" do
    root = Crune::Box.new(id: "root", direction: :column, padding: 0.0, background: "#000000")
    scroll = Crune::ScrollView.new("scroll", height: 100.0, stick_bottom: true)
    content = Crune::Box.new("content", direction: :column, height: 300.0)
    scroll << content
    root << scroll

    app = Crune::App.new(root, width: 200, height: 200, renderer: Crune::SoftwareRenderer.new)
    app.layout!
    scroll.scroll_offset_y.should eq(200.0)

    app.scroll("scroll", -50.0)
    app.tick
    scroll.scroll_offset_y.should eq(150.0)

    scroll.scroll_to_bottom
    app.tick
    scroll.scroll_offset_y.should eq(200.0)
  end

  it "paints edge fades when scrolled" do
    root = Crune::Box.new(id: "root", direction: :column, padding: 0.0, background: "#000000")
    scroll = Crune::ScrollView.new("scroll", height: 100.0, edge_fade: 16.0, background: "#111111")
    scroll << Crune::Box.new("content", height: 300.0)
    root << scroll

    app = Crune::App.new(root, width: 200, height: 200, renderer: Crune::SoftwareRenderer.new)
    app.scroll("scroll", 50.0)
    app.tick

    fades = scroll.overlays(scroll.frame, 1.0, nil)
    fades.size.should eq(Crune::ScrollView::FADE_BANDS * 2)
    fades.first.color.a.should be > fades.last.color.a
  end
end

describe Crune::VirtualList do
  it "materializes only rows near the viewport" do
    root = Crune::Box.new(id: "root", direction: :column, padding: 0.0, background: "#000000")
    list = Crune::VirtualList.new(
      "rows",
      1000,
      row_height: 20.0,
      height: 100.0,
      builder: ->(index : Int32) { Crune::Text.new("row-#{index}", "Row #{index}", width: 100.0) },
    )
    root << list

    app = Crune::App.new(root, width: 200, height: 200, renderer: Crune::SoftwareRenderer.new)
    app.layout!

    list.children.size.should be > 0
    list.children.size.should be < 20
    list.children.first.id.should eq("row-0")
  end

  it "recycles rows when scrolled and keeps the viewport covered" do
    root = Crune::Box.new(id: "root", direction: :column, padding: 0.0, background: "#000000")
    list = Crune::VirtualList.new(
      "rows",
      1000,
      row_height: 20.0,
      height: 100.0,
      builder: ->(index : Int32) { Crune::Text.new("row-#{index}", "Row #{index}", width: 100.0) },
    )
    root << list

    app = Crune::App.new(root, width: 200, height: 200, renderer: Crune::SoftwareRenderer.new)
    app.layout!
    list.scroll_to_index(500)
    app.layout!

    ids = list.children.map(&.id)
    ids.should contain("row-500")
    ids.should_not contain("row-0")
    list.scroll_offset_y.should eq(10_000.0)

    row = list.find("row-500").not_nil!
    row.frame.y.should be >= list.frame.y
    row.frame.y.should be < list.frame.bottom
  end

  it "supports variable row heights" do
    heights = [20.0, 40.0, 60.0, 20.0, 100.0, 30.0]
    root = Crune::Box.new(id: "root", direction: :column, padding: 0.0, background: "#000000")
    list = Crune::VirtualList.new(
      "rows",
      heights.size,
      row_height: ->(index : Int32) { heights[index] },
      height: 100.0,
      builder: ->(index : Int32) { Crune::Text.new("row-#{index}", "Row #{index}", width: 100.0) },
    )
    root << list

    app = Crune::App.new(root, width: 200, height: 200, renderer: Crune::SoftwareRenderer.new)
    app.layout!

    list.row_height_at(1).should eq(40.0)
    list.max_scroll_y.should eq(heights.sum - 100.0)

    list.scroll_to_index(2)
    app.layout!
    list.find("row-2").not_nil!.frame.y.should be_close(list.frame.y, 0.01)
    list.find("row-3").not_nil!.frame.y.should be_close(list.frame.y + 60.0, 0.01)

    list.scroll_to_index(4)
    app.layout!
    list.find("row-0").should be_nil
    list.find("row-4").not_nil!.frame.y.should be_close(list.frame.y, 0.01)
  end

  it "rebuilds cached rows after refresh" do
    data = ["Alpha", "Beta", "Gamma"]
    root = Crune::Box.new(id: "root", direction: :column, padding: 0.0, background: "#000000")
    list = Crune::VirtualList.new(
      "rows",
      data.size,
      row_height: 20.0,
      height: 80.0,
      builder: ->(index : Int32) { Crune::Text.new("row-#{index}", data[index], width: 100.0) },
    )
    root << list

    app = Crune::App.new(root, width: 200, height: 200, renderer: Crune::SoftwareRenderer.new)
    app.layout!
    list.find("row-0").not_nil!.label.should eq("Alpha")

    data[0] = "Changed"
    list.refresh
    app.layout!
    list.find("row-0").not_nil!.label.should eq("Changed")
  end
end
