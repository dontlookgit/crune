require "./spec_helper"

describe "HiDPI rendering" do
  it "renders GPU targets in physical pixels and scissors clipped content" do
    root = Crune::Box.new(id: "root", padding: 0.0, background: "#000000")
    scroll = Crune::ScrollView.new("list", width: 80.0, height: 20.0, padding: 0.0)
    scroll << Crune::Box.new("red", height: 30.0, background: "#FF0000")
    scroll << Crune::Box.new("green", height: 30.0, background: "#00FF00")
    root << scroll

    renderer = Crune::WgpuRenderer.new
    renderer.pixel_scale = 2.0
    begin
      app = Crune::App.new(root, width: 100, height: 80, renderer: renderer)
      frame = app.render

      frame.width.should eq(200)
      frame.height.should eq(160)
      frame.pixel(20, 20).should eq(Crune::Color.new(0xFF, 0x00, 0x00))
      frame.pixel(20, 50).should eq(Crune::Color.new(0x00, 0x00, 0x00))
      frame.pixel(180, 20).should eq(Crune::Color.new(0x00, 0x00, 0x00))

      green_pixels = 0
      (0...frame.height).each do |y|
        (0...frame.width).each do |x|
          pixel = frame.pixel(x, y)
          green_pixels += 1 if pixel == Crune::Color.new(0x00, 0xFF, 0x00)
        end
      end
      green_pixels.should eq(0)
    ensure
      renderer.close
    end
  end

  it "rasterizes real font glyphs at the physical font size" do
    Crune::Fonts.register("inter", File.expand_path("../assets/fonts/InterVariable.ttf", __DIR__))
    text = Crune::Text.new("text", "Crune", font_family: "inter", font_size: 18, color: "#FFFFFF")
    root = Crune::Box.new(id: "root", padding: 10.0, background: "#000000")
    root << text
    Crune::App.new(root, width: 200, height: 80)

    logical = [] of Crune::Rect
    physical = [] of Crune::Rect
    Crune::TextPainter.each_glyph_run(text, 1.0) { |x, y, w, h, _alpha| logical << Crune::Rect.new(x, y, w.to_f64, h.to_f64) }
    Crune::TextPainter.each_glyph_run(text, 2.0) { |x, y, w, h, _alpha| physical << Crune::Rect.new(x, y, w.to_f64, h.to_f64) }

    logical.should_not be_empty
    physical.should_not be_empty
    logical.first.x.should be >= text.frame.x
    physical.first.x.should be >= text.frame.x * 2.0
    physical.max_of(&.right).should be > logical.max_of(&.right) * 1.8
    physical.size.should be > logical.size
    physical.max_of(&.y).should be > logical.max_of(&.y) * 1.8
  end
end
