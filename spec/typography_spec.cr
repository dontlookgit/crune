require "./spec_helper"

private def white_text_quads(align : Crune::TextAlign) : Array(Crune::Quad)
  root = Crune::Box.new(id: "root", direction: :column, padding: 0.0, background: "#000000")
  root << Crune::Text.new(
    "label",
    "AB",
    width: 100.0,
    height: 20.0,
    font_scale: 1,
    color: "#FFFFFF",
    text_align: align,
  )
  app = Crune::App.new(root, width: 100, height: 20, renderer: Crune::SoftwareRenderer.new)
  app.layout!
  Crune::QuadBuilder.build(root).compact_map do |op|
    next unless op.is_a?(Crune::Quad)
    quad = op
    next unless quad.color == Crune::Color::WHITE
    next unless quad.rect.width <= 1.0
    quad
  end
end

describe "typography" do
  it "measures letter spacing in the bitmap fallback" do
    style = Crune::Style.new(font_scale: 1)
    Crune::TextMetrics.width("AB", style).should eq(11.0)

    spaced = Crune::Style.new(font_scale: 1, letter_spacing: 3.0)
    Crune::TextMetrics.width("AB", spaced).should eq(14.0)
    Crune::BitmapFont.width("A\nAB", 1, 3.0).should eq(14.0)
  end

  it "clamps text to max_lines" do
    style = Crune::Style.new(font_scale: 1, max_lines: 2)
    Crune::TextMetrics.layout_text("one\ntwo\nthree", style, 100.0).should eq("one\ntwo")
    Crune::TextMetrics.height("one\ntwo\nthree", style).should eq(Crune::TextMetrics.height("one\ntwo", style))
  end

  it "adds an ellipsis when max_lines truncates" do
    style = Crune::Style.new(font_scale: 1, max_lines: 2, ellipsis: true)
    Crune::TextMetrics.layout_text("one\ntwo\nthree", style, 100.0).should eq("one\ntwo...")
  end

  it "does not change text within the line limit" do
    style = Crune::Style.new(font_scale: 1, max_lines: 3, ellipsis: true)
    Crune::TextMetrics.layout_text("one\ntwo", style, 100.0).should eq("one\ntwo")
  end

  it "aligns text start, center, and end" do
    start_x = white_text_quads(Crune::TextAlign::Start).min_of { |quad| quad.rect.x }
    center_x = white_text_quads(Crune::TextAlign::Center).min_of { |quad| quad.rect.x }
    end_x = white_text_quads(Crune::TextAlign::End).min_of { |quad| quad.rect.x }

    start_x.should be_close(0.0, 0.01)
    center_x.should be_close(44.0, 0.01)
    end_x.should be_close(89.0, 0.01)
  end

  it "resolves a registered weight variant" do
    font = Crune::Fonts.register("Inter:700", "assets/fonts/InterVariable.ttf")
    Crune::Fonts.resolve("Inter", 700).should be(font)
    Crune::Fonts.resolve("Inter", 400).should be_nil
  end

  it "applies letter spacing to real font metrics" do
    Crune::Fonts.register("Inter", "assets/fonts/InterVariable.ttf")
    plain = Crune::Style.new(font_family: "Inter", font_size: 16)
    spaced = Crune::Style.new(font_family: "Inter", font_size: 16, letter_spacing: 2.0)

    Crune::TextMetrics.width("Hello", spaced).should eq(
      Crune::TextMetrics.width("Hello", plain) + 8.0
    )
  end
end
