require "./spec_helper"

describe Crune::SoftwareRenderer do
  it "renders a PNG with the requested dimensions" do
    root = Crune::Box.new(id: "root", background: "#112233")
    app = Crune::App.new(root, width: 96, height: 64, renderer: Crune::SoftwareRenderer.new)
    path = File.join(SpecSupport.output_dir, "frame.png")

    frame = app.screenshot(path)

    frame.width.should eq(96)
    frame.height.should eq(64)
    File.exists?(path).should be_true
    File.size(path).should be > 0

    image = StumpyPNG.read(path)
    image.width.should eq(96)
    image.height.should eq(64)
  end

  it "writes background, child fills, and text pixels" do
    root = Crune::Box.new(id: "root", direction: :column, padding: 10.0, background: "#000000")
    card = Crune::Box.new(id: "card", width: 50.0, height: 20.0, background: "#FF0000")
    card << Crune::Text.new("label", "A", font_scale: 1, color: "#FFFFFF")
    root << card

    app = Crune::App.new(root, width: 80, height: 60, renderer: Crune::SoftwareRenderer.new)
    frame = app.render

    frame.pixel(0, 0).should eq(Crune::Color.new(0, 0, 0))
    frame.pixel(10, 10).should eq(Crune::Color.new(255, 0, 0))
    # The white "A" glyph starts at (10, 10), so at least one white pixel must
    # be present in the card.
    has_white = false
    (10...30).each do |y|
      (10...60).each do |x|
        has_white = true if frame.pixel(x, y).r == 255_u8 && frame.pixel(x, y).g == 255_u8
      end
    end
    has_white.should be_true
  end

  it "creates missing parent directories for screenshot output" do
    root = Crune::Box.new(id: "root")
    app = Crune::App.new(root, width: 16, height: 16, renderer: Crune::SoftwareRenderer.new)
    path = File.join(SpecSupport.output_dir, "nested", "dir", "out.png")

    app.screenshot(path)
    File.exists?(path).should be_true
  end

  it "changes button color on hover" do
    root = Crune::Box.new(id: "root", background: "#000000")
    button = Crune::Button.new(
      id: "button",
      label: "OK",
      width: 100.0,
      height: 40.0,
      padding: 0.0,
      background: "#202020",
    )
    root << button
    app = Crune::App.new(root, width: 120, height: 60, renderer: Crune::SoftwareRenderer.new)

    normal = app.render.pixel(5, 5)
    app.hover("button")
    app.tick
    hovered = app.render.pixel(5, 5)

    hovered.r.should be > normal.r
  end
end
