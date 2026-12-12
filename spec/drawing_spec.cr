require "./spec_helper"

describe Crune::Pixels do
  it "round-trips PNG data and reads individual pixels" do
    pixels = Crune::Pixels.solid(3, 2, Crune::Color.new(10, 20, 30, 255))
      .with_rect(1, 0, 1, 1, Crune::Color.new(200, 100, 50, 128))

    pixels.width.should eq(3)
    pixels.height.should eq(2)
    pixels.pixel(0, 0).should eq(Crune::Color.new(10, 20, 30, 255))
    pixels.pixel(1, 0).should eq(Crune::Color.new(200, 100, 50, 128))

    decoded = Crune::Pixels.from_png(pixels.to_png)
    decoded.width.should eq(3)
    decoded.height.should eq(2)
    decoded.pixel(0, 0).should eq(Crune::Color.new(10, 20, 30, 255))
    decoded.pixel(1, 0).should eq(Crune::Color.new(200, 100, 50, 128))
  end

  it "rasterizes SVG through the bundled pure-Crystal backend" do
    Crune::Pixels.svg_available?.should be_true

    path = File.join(SpecSupport.output_dir, "icon.svg")
    File.write(path, <<-SVG)
      <svg xmlns="http://www.w3.org/2000/svg" width="16" height="16">
        <path d="M2 2 L14 2 L8 14 Z" fill="#FF0000"/>
      </svg>
      SVG

    previous = ENV["PATH"]?
    ENV.delete("PATH")
    begin
      pixels = Crune::Pixels.from_svg(path, width: 8, height: 8)
      pixels.width.should eq(8)
      pixels.height.should eq(8)
      pixels.pixel(4, 4).r.should be > 200
    ensure
      ENV["PATH"] = previous if previous
    end
  end

  it "fits images into a destination rect" do
    rect, sx, sy, sw, sh = Crune::Pixels.fit_rect(Crune::Rect.new(0.0, 0.0, 20.0, 40.0), 10, 10, Crune::ImageFit::Contain)
    rect.x.should eq(0.0)
    rect.y.should eq(10.0)
    rect.width.should eq(20.0)
    rect.height.should eq(20.0)
    {sx, sy, sw, sh}.should eq({0.0, 0.0, 1.0, 1.0})

    cover_rect, cx, cy, cw, ch = Crune::Pixels.fit_rect(Crune::Rect.new(0.0, 0.0, 20.0, 40.0), 10, 10, Crune::ImageFit::Cover)
    cover_rect.width.should eq(20.0)
    cover_rect.height.should eq(40.0)
    cw.should be_close(0.5, 1e-9)
    ch.should be_close(1.0, 1e-9)
    cx.should be_close(0.25, 1e-9)
    cy.should eq(0.0)
  end
end

describe Crune::Image do
  it "renders pixels into its frame and respects image fit" do
    root = Crune::Box.new(id: "root", direction: :column, padding: 0.0, background: "#000000")
    image = Crune::Image.new(
      "logo",
      Crune::Pixels.solid(2, 2, Crune::Color.new(255, 0, 0, 255)),
      width: 20.0,
      height: 20.0,
      fit: :fill,
    )
    root << image

    app = Crune::App.new(root, width: 40, height: 40, renderer: Crune::SoftwareRenderer.new)
    frame = app.render

    frame.pixel(5, 5).should eq(Crune::Color.new(255, 0, 0))
    frame.pixel(25, 25).should eq(Crune::Color.new(0, 0, 0))
  end

  it "letterboxes contain fit images" do
    root = Crune::Box.new(id: "root", direction: :column, padding: 0.0, background: "#000000")
    root << Crune::Image.new(
      "logo",
      Crune::Pixels.solid(2, 2, Crune::Color.new(0, 255, 0, 255)),
      width: 20.0,
      height: 40.0,
      fit: :contain,
    )

    app = Crune::App.new(root, width: 40, height: 60, renderer: Crune::SoftwareRenderer.new)
    frame = app.render

    frame.pixel(5, 5).should eq(Crune::Color.new(0, 0, 0))
    frame.pixel(5, 20).should eq(Crune::Color.new(0, 255, 0))
  end

  it "sizes itself from the pixel buffer when no size is given" do
    root = Crune::Box.new(id: "root", direction: :row, align_items: :start, padding: 0.0, background: "#000000")
    image = Crune::Image.new("logo", Crune::Pixels.solid(8, 6, Crune::Color.new(255, 255, 0, 255)))
    root << image

    app = Crune::App.new(root, width: 40, height: 40, renderer: Crune::SoftwareRenderer.new)
    app.layout!

    image.frame.width.should eq(8.0)
    image.frame.height.should eq(6.0)
  end

  it "tints images with multiply and replace modes" do
    root = Crune::Box.new(id: "root", direction: :column, padding: 0.0, background: "#000000")
    root << Crune::Image.new(
      "replace",
      Crune::Pixels.solid(2, 2, Crune::Color.new(200, 100, 50, 255)),
      width: 20.0,
      height: 20.0,
      fit: :fill,
      tint: "#00FF00",
      tint_mode: :replace,
    )
    root << Crune::Image.new(
      "multiply",
      Crune::Pixels.solid(2, 2, Crune::Color.new(255, 255, 255, 255)),
      position: :absolute,
      top: 0.0,
      left: 0.0,
      width: 10.0,
      height: 10.0,
      fit: :fill,
      tint: "#FF0000",
      tint_mode: :multiply,
    )

    app = Crune::App.new(root, width: 40, height: 40, renderer: Crune::SoftwareRenderer.new)
    frame = app.render

    frame.pixel(5, 5).should eq(Crune::Color.new(255, 0, 0))
    frame.pixel(15, 15).should eq(Crune::Color.new(0, 255, 0))
  end

  it "dims images when disabled" do
    root = Crune::Box.new(id: "root", direction: :column, padding: 0.0, background: "#000000")
    image = Crune::Image.new(
      "logo",
      Crune::Pixels.solid(2, 2, Crune::Color.new(255, 0, 0, 255)),
      width: 20.0,
      height: 20.0,
      fit: :fill,
    )
    image.disabled = true
    root << image

    app = Crune::App.new(root, width: 40, height: 40, renderer: Crune::SoftwareRenderer.new)
    frame = app.render

    frame.pixel(5, 5).r.should be < 200
  end
end

describe Crune::Canvas do
  it "renders on_paint primitives with logical local coordinates" do
    root = Crune::Box.new(id: "root", direction: :column, padding: 0.0, background: "#000000")
    canvas = Crune::Canvas.new("canvas", width: 30.0, height: 30.0)
    canvas.on_paint do |p|
      p.rect(0, 0, 10, 10, "#FF0000")
      p.circle(20, 20, 5, "#00FF00")
    end
    root << canvas

    app = Crune::App.new(root, width: 40, height: 40, renderer: Crune::SoftwareRenderer.new)
    frame = app.render

    frame.pixel(5, 5).should eq(Crune::Color.new(255, 0, 0))
    frame.pixel(20, 20).should eq(Crune::Color.new(0, 255, 0))
    frame.pixel(35, 35).should eq(Crune::Color.new(0, 0, 0))
  end

  it "supports axis-aligned lines and polygons" do
    root = Crune::Box.new(id: "root", direction: :column, padding: 0.0, background: "#000000")
    canvas = Crune::Canvas.new("canvas", width: 30.0, height: 30.0)
    canvas.on_paint do |p|
      p.line(2, 2, 28, 2, "#FFFFFF", width: 3)
      p.polygon([{10.0, 10.0}, {20.0, 10.0}, {15.0, 25.0}], "#0000FF")
    end
    root << canvas

    app = Crune::App.new(root, width: 40, height: 40, renderer: Crune::SoftwareRenderer.new)
    frame = app.render

    frame.pixel(15, 2).should eq(Crune::Color.new(255, 255, 255))
    frame.pixel(15, 15).should eq(Crune::Color.new(0, 0, 255))
  end
end

describe Crune::Shape do
  it "draws rectangles, circles, and lines" do
    root = Crune::Box.new(id: "root", direction: :column, padding: 0.0, background: "#000000")
    root << Crune::Shape.rect("rect", color: "#FF0000", width: 10.0, height: 10.0)
    root << Crune::Shape.circle("circle", color: "#00FF00", width: 10.0, height: 10.0)
    root << Crune::Shape.line("line", color: "#FFFFFF", x1: 0.0, y1: 5.0, x2: 20.0, y2: 5.0, height: 10.0, width: 20.0)

    app = Crune::App.new(root, width: 40, height: 60, renderer: Crune::SoftwareRenderer.new)
    frame = app.render

    frame.pixel(2, 2).should eq(Crune::Color.new(255, 0, 0))
    frame.pixel(5, 15).should eq(Crune::Color.new(0, 255, 0))
    frame.pixel(10, 25).should eq(Crune::Color.new(255, 255, 255))
  end
end
