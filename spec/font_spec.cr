require "./spec_helper"

module FontSpecSupport
  INTER_PATH = File.expand_path("../assets/fonts/InterVariable.ttf", __DIR__)

  KERN_FONT_CANDIDATES = [
    "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf",
    "/usr/share/fonts/dejavu/DejaVuSans.ttf",
    "/Library/Fonts/DejaVuSans.ttf",
  ]

  def self.inter_font : Crune::Font
    Crune::Font.new("inter", INTER_PATH)
  end

  def self.kern_font_path : String?
    KERN_FONT_CANDIDATES.find { |path| File.file?(path) }
  end
end

describe Crune::Font do
  it "loads a TTF and reports family and style names" do
    font = FontSpecSupport.inter_font

    font.family.should_not be_empty
    font.family.downcase.should contain("inter")
    font.style_name.should_not be_empty
  end

  it "measures monotonically increasing widths across font sizes" do
    font = FontSpecSupport.inter_font
    small = font.measure_width("Crune defaults", 16)
    large = font.measure_width("Crune defaults", 32)

    small.should be > 0.0
    large.should be > small
  end

  it "measures WWW wider than iii" do
    font = FontSpecSupport.inter_font

    font.measure_width("WWW", 24).should be > font.measure_width("iii", 24)
  end

  it "scales line height and ascent from FreeType size metrics" do
    font = FontSpecSupport.inter_font
    small_height = font.line_height(16)
    large_height = font.line_height(32)
    small_ascent = font.ascent(16)
    large_ascent = font.ascent(32)

    large_height.should be > small_height
    large_ascent.should be > small_ascent
    font.ascent(32).should be <= font.line_height(32)
  end

  it "handles empty strings, spaces, and missing glyphs without crashing" do
    font = FontSpecSupport.inter_font

    font.measure_width("", 24).should eq(0.0)
    font.measure_height("", 24).should eq(font.line_height(24))
    font.measure_width(" A ", 24).should be > font.measure_width(" A", 24)
    font.measure_width("A\u{1F642}V", 24).should be > 0.0

    runs = 0
    font.each_glyph_run("A\u{1F642}V", 24, 0.0, 30.0) { |_x, _y, _w, _h, _alpha| runs += 1 }
    runs.should be > 0
  end

  it "emits antialiased alpha runs" do
    font = FontSpecSupport.inter_font
    alphas = [] of UInt8
    font.each_glyph_run("Ag", 48, 0.0, 50.0) { |_x, _y, _w, _h, alpha| alphas << alpha }

    alphas.any?(&.> 0_u8).should be_true
    alphas.any? { |alpha| alpha > 0_u8 && alpha < 255_u8 }.should be_true
  end

  # `pending` cannot be called inside `it`, so choose the example at load time.
  if kern_path = FontSpecSupport.kern_font_path
    it "applies FreeType kerning when the font has a legacy kern table" do
      font = Crune::Font.new("kern-test", kern_path)
      av = font.measure_width("AV", 64)
      independent = font.measure_width("A", 64) + font.measure_width("V", 64)

      av.should_not eq(independent)
    end
  else
    pending "applies FreeType kerning (no system font with a legacy kern table)"
  end

  it "clamps invalid pixel sizes to one" do
    font = FontSpecSupport.inter_font

    font.line_height(0).should eq(font.line_height(1))
    font.measure_width("A", -10).should eq(font.measure_width("A", 1))
  end
end

describe Crune::Fonts do
  it "resolves exact names, configured defaults, and the default registration" do
    font = FontSpecSupport.inter_font
    Crune::Fonts.register("inter", font).should be(font)
    Crune::Fonts.resolve("inter").should be(font)
    Crune::Fonts.resolve("missing").should be_nil

    Crune::Fonts.default = "inter"
    Crune::Fonts.resolve("missing").should be(font)

    Crune::Fonts.default = "also-missing"
    Crune::Fonts.resolve("missing").should be_nil
    Crune::Fonts.register("default", font)
    Crune::Fonts.resolve("missing").should be(font)
  end

  it "registers by path and validates names" do
    font = Crune::Fonts.register("inter", FontSpecSupport::INTER_PATH)
    Crune::Fonts.resolve("inter").should be(font)

    expect_raises(ArgumentError) { Crune::Fonts.register("", font) }
    expect_raises(ArgumentError) { Crune::Fonts.default = "" }
  end
end

describe Crune::TextMetrics do
  it "preserves exact BitmapFont metrics when no font is registered" do
    style = Crune::Style.new(font_scale: 3)
    Crune::TextMetrics.font_for(style).should be_nil
    Crune::TextMetrics.width("Bitmap fallback", style).should eq(Crune::BitmapFont.width("Bitmap fallback", 3))
    Crune::TextMetrics.height("Bitmap fallback", style).should eq(Crune::BitmapFont.height("Bitmap fallback", 3))
  end

  it "uses registered fonts, derives size from font_scale, and applies default fallbacks" do
    font = Crune::Fonts.register("inter", FontSpecSupport::INTER_PATH)
    Crune::Fonts.default = "inter"
    style = Crune::Style.new(font_family: "does-not-exist", font_scale: 2)

    Crune::TextMetrics.font_for(style).should be(font)
    Crune::TextMetrics.pixel_size(style).should eq(16)
    Crune::TextMetrics.width("Typography", style).should eq(font.measure_width("Typography", 16))

    explicit = Crune::Style.new(font_family: "inter", font_size: 30)
    Crune::TextMetrics.width("Typography", explicit).should eq(font.measure_width("Typography", 30))
  end

  it "preserves multiline trailing newlines in font metrics" do
    font = Crune::Fonts.register("inter", FontSpecSupport::INTER_PATH)
    style = Crune::Style.new(font_family: "inter", font_size: 24)

    Crune::TextMetrics.height("Line one\n", style).should eq(font.line_height(24) * 2)
    Crune::TextMetrics.height("Line one", style).should eq(font.line_height(24))
  end
end

describe "font-aware layout and styling" do
  it "uses real font metrics for intrinsic text and button sizing" do
    font = Crune::Fonts.register("inter", FontSpecSupport::INTER_PATH)
    root = Crune::Box.new(id: "root", direction: :column)
    text = Crune::Text.new("text", "Inter layout", font_family: "inter", font_size: 32)
    button = Crune::Button.new("button", "OK", font_family: "inter", font_size: 20, padding: 4.0)
    root << text << button

    Crune::App.new(root, width: 400, height: 300)

    text.frame.height.should eq(font.line_height(32))
    button.frame.height.should eq(font.line_height(20) + 8.0)

    row = Crune::Box.new(id: "row", direction: :row)
    row_text = Crune::Text.new("row-text", "Inter layout", font_family: "inter", font_size: 32)
    row_button = Crune::Button.new("row-button", "OK", font_family: "inter", font_size: 20, padding: 4.0)
    row << row_text << row_button
    Crune::App.new(row, width: 500, height: 100)

    row_text.frame.width.should eq(font.measure_width("Inter layout", 32))
    row_button.frame.width.should eq(font.measure_width("OK", 20) + 8.0)
  end

  it "exposes font fields in the tree JSON" do
    root = Crune::Box.new(id: "root")
    root << Crune::Text.new("text", "Snapshot", font_family: "inter", font_size: 28)
    app = Crune::App.new(root, width: 300, height: 100)
    style = JSON.parse(app.tree_snapshot.to_json)["root"]["children"][0]["style"]

    style["font_family"].should eq("inter")
    style["font_size"].as_i.should eq(28)
  end

  it "validates font styling at construction and assignment time" do
    expect_raises(ArgumentError) { Crune::Style.new(font_family: "") }
    expect_raises(ArgumentError) { Crune::Style.new(font_size: 0) }
    expect_raises(ArgumentError) { Crune::Text.new("bad", "Text", font_size: -1) }

    style = Crune::Style.new
    expect_raises(ArgumentError) { style.font_family = "" }
    expect_raises(ArgumentError) { style.font_size = 0 }
    style.font_family = "inter"
    style.font_size = 18
    style.font_family.should eq("inter")
    style.font_size.should eq(18)
  end
end

describe "font-aware rendering" do
  it "renders antialiased font pixels through SoftwareRenderer" do
    Crune::Fonts.register("inter", FontSpecSupport::INTER_PATH)
    root = Crune::Box.new(id: "root", padding: 10.0, background: "#000000")
    text = Crune::Text.new("text", "Software font", font_family: "inter", font_size: 28, color: "#FFFFFF")
    root << text
    app = Crune::App.new(root, width: 300, height: 100, renderer: Crune::SoftwareRenderer.new)
    frame = app.render
    frame_node = app.node("text").frame

    non_background = 0
    (frame_node.y.to_i...(frame_node.y + frame_node.height).to_i).each do |y|
      (frame_node.x.to_i...(frame_node.x + frame_node.width).to_i).each do |x|
        pixel = frame.pixel(x, y)
        non_background += 1 unless pixel.r == 0_u8 && pixel.g == 0_u8 && pixel.b == 0_u8
      end
    end

    non_background.should be > 0
  end

  it "renders font pixels through the wgpu offscreen quad path" do
    Crune::Fonts.register("inter", FontSpecSupport::INTER_PATH)
    root = Crune::Box.new(id: "root", padding: 10.0, background: "#000000")
    text = Crune::Text.new("text", "GPU font", font_family: "inter", font_size: 28, color: "#FFFFFF")
    root << text
    renderer = Crune::WgpuRenderer.new

    begin
      app = Crune::App.new(root, width: 300, height: 100, renderer: renderer)
      frame = app.render
      frame_node = app.node("text").frame

      non_background = 0
      (frame_node.y.to_i...(frame_node.y + frame_node.height).to_i).each do |y|
        (frame_node.x.to_i...(frame_node.x + frame_node.width).to_i).each do |x|
          pixel = frame.pixel(x, y)
          non_background += 1 unless pixel.r == 0_u8 && pixel.g == 0_u8 && pixel.b == 0_u8
        end
      end

      non_background.should be > 0
    ensure
      renderer.close
    end
  end
end
