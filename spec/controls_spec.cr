require "./spec_helper"

private def control_app(root : Crune::Node, width = 300, height = 200) : Crune::App
  Crune::App.new(root, width: width, height: height, renderer: Crune::SoftwareRenderer.new(Crune::Color::BLACK))
end

describe Crune::Checkbox do
  it "toggles on click and Space and reports checked state" do
    root = Crune::Box.new("root", direction: :row, align_items: :start)
    agree = Crune::Checkbox.new("agree", "I agree")
    changes = [] of Bool
    agree.on_change { |value| changes << value }
    root << agree
    app = control_app(root)

    app.click("agree")
    app.tick
    agree.checked?.should be_true
    app.key_press("Space")
    app.tick
    agree.checked?.should be_false
    changes.should eq([true, false])

    json = JSON.parse(app.tree_snapshot.to_json)["root"]["children"][0]
    json["role"].should eq("checkbox")
    json["checked"].as_bool.should be_false

    # Indicator (14px for the 5x7 font at scale 2) + 8px gap + label + padding.
    agree.frame.width.should eq(Crune::BitmapFont.width("I agree", 2) + 14.0 + 8.0 + 8.0)
  end

  it "draws the accent indicator when checked" do
    root = Crune::Box.new("root", direction: :row, align_items: :start)
    agree = Crune::Checkbox.new("agree", "Yes", checked: true, accent: "#FF0000")
    root << agree
    frame = control_app(root).render

    # Indicator starts at padding (4, 4) and is 14px square; sample its rim.
    frame.pixel(6, 10).should eq(Crune::Color.new(0xFF, 0, 0))
  end
end

describe Crune::Switch do
  it "is a checkbox with the switch role and a track" do
    root = Crune::Box.new("root", direction: :row, align_items: :start)
    dark = Crune::Switch.new("dark", "Dark mode", checked: true, accent: "#00FF00")
    root << dark
    app = control_app(root)

    dark.role.should eq("switch")
    dark.label_offset_x.should eq(25.0 + Crune::Checkbox::INDICATOR_GAP)
    app.render.pixel(9, 11).should eq(Crune::Color.new(0, 0xFF, 0))

    app.click("dark")
    app.tick
    dark.checked?.should be_false
  end
end

describe Crune::ProgressBar do
  it "clamps its value and paints the filled fraction" do
    root = Crune::Box.new("root")
    bar = Crune::ProgressBar.new("bar", 1.5, accent: "#FF0000", background: "#0000FF")
    root << bar
    bar.value.should eq(1.0)
    bar.value = 0.25
    app = control_app(root, 100, 40)
    frame = app.render

    bar.frame.height.should eq(8.0)
    frame.pixel(12, 4).should eq(Crune::Color.new(0xFF, 0, 0))
    frame.pixel(60, 4).should eq(Crune::Color.new(0, 0, 0xFF))
    JSON.parse(app.tree_snapshot.to_json)["root"]["children"][0]["progress"].as_f.should eq(0.25)
  end
end

describe "Disabled nodes" do
  it "ignore input, leave focus cycling and hit testing, and render dimmed" do
    root = Crune::Box.new("root", direction: :column, gap: 4.0)
    enabled = Crune::Button.new("enabled", "On")
    disabled = Crune::Button.new("disabled", "Off", background: "#FF0000")
    input = Crune::TextInput.new("input", "Name")
    clicks = 0
    disabled.on_click { clicks += 1 }
    disabled.disabled = true
    input.disabled = true
    root << enabled << disabled << input
    app = control_app(root)

    app.click("disabled")
    app.type_text("input", "x")
    app.tick
    clicks.should eq(0)
    input.value.should eq("")

    app.key_press("Tab")
    app.tick
    app.focused_node_id.should eq("enabled")
    app.key_press("Tab")
    app.tick
    app.focused_node_id.should eq("enabled")

    center_x = disabled.frame.x + disabled.frame.width / 2.0
    center_y = disabled.frame.y + disabled.frame.height / 2.0
    app.hit_test(center_x, center_y, interactive_only: true).should be_nil

    pixel = app.render.pixel((disabled.frame.x + 2).to_i, (disabled.frame.y + 2).to_i)
    pixel.r.should be < 0xFF_u8
    pixel.r.should be > 0_u8

    states = JSON.parse(app.tree_snapshot.to_json)["root"]["children"]
    states[1]["state"]["disabled"].as_bool.should be_true
    states[0]["state"].as_h.has_key?("disabled").should be_false
  end

  it "disable a whole subtree through an ancestor" do
    root = Crune::Box.new("root")
    group = Crune::Box.new("group")
    button = Crune::Button.new("inner", "Inner")
    group << button
    root << group
    group.disabled = true

    button.effectively_disabled?.should be_true
    button.interactive?.should be_false
    button.focusable?.should be_false
  end
end
