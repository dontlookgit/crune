require "./spec_helper"

describe Crune::TreeSnapshot do
  it "serializes the laid-out tree and accessibility state as JSON" do
    root = Crune::Box.new(id: "root", direction: :column, padding: 10.0, gap: 5.0)
    button = Crune::Button.new(
      id: "increment",
      label: "Increment",
      width: 120.0,
      padding: 6.0,
      background: "#2563EB",
      border: "#FFFFFF",
      border_width: 1.0,
    )
    root << Crune::Text.new("title", "Hello", font_scale: 3) << button

    app = Crune::App.new(root, width: 320, height: 200)
    app.hover("increment")
    app.tick

    snapshot = app.tree_snapshot
    parsed = JSON.parse(snapshot.to_json)
    root_json = parsed["root"]
    button_json = root_json["children"][1]

    parsed["viewport"]["width"].as_f.should eq(320.0)
    root_json["id"].should eq("root")
    root_json["role"].should eq("container")
    button_json["id"].should eq("increment")
    button_json["role"].should eq("button")
    button_json["label"].should eq("Increment")
    button_json["state"]["hovered"].as_bool.should be_true
    button_json["state"]["focused"].as_bool.should be_false
    button_json["state"]["pressed"].as_bool.should be_false
    button_json["style"]["flex_direction"].should eq("row")
    root_json["style"]["flex_direction"].should eq("column")
    button_json["style"]["background"].should eq("#2563EB")
    button_json["style"]["border_color"].should eq("#FFFFFF")
    button_json["style"]["border_width"].as_f.should eq(1.0)
    button_json["frame"]["x"].as_f.should eq(10.0)
    button_json["frame"]["width"].as_f.should eq(120.0)
  end

  it "produces non-negative frames inside the viewport for the demo layout" do
    root = Crune::Box.new(id: "root", padding: 8.0, gap: 4.0)
    left = Crune::Box.new(id: "left", direction: :row, width: 100.0, height: 40.0)
    left << Crune::Text.new("left-text", "A")
    right = Crune::Box.new(id: "right", height: 20.0)
    root << left << right

    snapshot = Crune::App.new(root, width: 200, height: 120).tree_snapshot
    frames = [] of Crune::Rect
    stack = [snapshot.root] of Crune::NodeSnapshot
    while node = stack.pop?
      frames << node.frame
      node.children.each { |child| stack << child }
    end

    frames.each do |frame|
      frame.x.should be >= 0.0
      frame.y.should be >= 0.0
      frame.width.should be >= 0.0
      frame.height.should be >= 0.0
      (frame.x + frame.width).should be <= snapshot.viewport.width
      (frame.y + frame.height).should be <= snapshot.viewport.height
    end
  end

  it "pretty prints valid JSON" do
    app = Crune::App.new(Crune::Box.new(id: "root"), width: 64, height: 64)
    json = app.tree_snapshot.to_pretty_json

    json.should contain(%("viewport": {))
    JSON.parse(json)["root"]["id"].should eq("root")
  end

  it "round-trips through JSON::Serializable" do
    root = Crune::Box.new(id: "root", padding: 4.0)
    root << Crune::Button.new("go", "Go", width: 80.0)
    app = Crune::App.new(root, width: 120, height: 80)

    restored = Crune::TreeSnapshot.from_json(app.tree_snapshot.to_json)

    restored.viewport.width.should eq(120.0)
    restored.root.id.should eq("root")
    restored.root.children[0].role.should eq("button")
    restored.root.children[0].frame.width.should eq(80.0)
  end
end
