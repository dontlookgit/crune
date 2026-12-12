require "./spec_helper"

describe Crune::WgpuRenderer do
  it "is the default renderer without initializing the GPU eagerly" do
    renderer = Crune::App.new(Crune::Box.new(id: "root")).renderer
    renderer.should be_a(Crune::WgpuRenderer)
    renderer.as(Crune::WgpuRenderer).initialized?.should be_false
  end

  it "renders offscreen, strips row padding, and matches the JSON button frame" do
    root = Crune::Box.new(
      id: "root",
      direction: :column,
      padding: 10.0,
      gap: 8.0,
      background: "#0B0F17",
    )
    root << Crune::Text.new(id: "title", text: "GPU", font_scale: 3, color: "#FFFFFF")
    root << Crune::Button.new(
      id: "increment",
      label: "Increment",
      width: 180.0,
      height: 42.0,
      padding: 10.0,
      background: "#2563EB",
      foreground: "#FFFFFF",
    )

    path = File.join(SpecSupport.output_dir, "wgpu-frame.png")
    renderer = Crune::WgpuRenderer.new
    begin
      app = Crune::App.new(root, width: 300, height: 200, renderer: renderer)
      snapshot = app.tree_snapshot
      button_json = JSON.parse(snapshot.to_json)["root"]["children"][1]
      button_frame = button_json["frame"]

      frame = app.screenshot(path)

      frame.width.should eq(300)
      frame.height.should eq(200)
      File.exists?(path).should be_true
      File.size(path).should be > 0
      renderer.adapter_description.should_not be_nil
      renderer.initialized?.should be_true

      # 300 * 4 = 1200 bytes per row is not 256-byte aligned, so this exercises
      # the staging-buffer padding strip in WgpuRenderer#read_staging.
      x = button_frame["x"].as_f.to_i + 5
      y = button_frame["y"].as_f.to_i + 5
      frame.pixel(x, y).should eq(Crune::Color.new(0x25, 0x63, 0xEB))
      frame.pixel(0, 0).should eq(Crune::Color.new(0x0B, 0x0F, 0x17))

      png = StumpyPNG.read(path)
      png.width.should eq(300)
      png.height.should eq(200)
      rgba = png[x, y]
      {rgba.r >> 8, rgba.g >> 8, rgba.b >> 8, rgba.a >> 8}.should eq({0x25_u16, 0x63_u16, 0xEB_u16, 255_u16})
    ensure
      renderer.close
    end
  end

  it "renders textured images offscreen" do
    root = Crune::Box.new(id: "root", direction: :column, padding: 0.0, background: "#000000")
    root << Crune::Image.new(
      "logo",
      Crune::Pixels.solid(2, 2, Crune::Color.new(0, 200, 255, 255)),
      width: 20.0,
      height: 20.0,
      fit: :fill,
    )

    renderer = Crune::WgpuRenderer.new
    begin
      app = Crune::App.new(root, width: 40, height: 40, renderer: renderer)
      renderer.image_cache_size.should eq(0)
      frame = app.render
      frame.pixel(5, 5).should eq(Crune::Color.new(0, 200, 255))
      frame.pixel(25, 25).should eq(Crune::Color.new(0, 0, 0))
      renderer.image_cache_size.should eq(1)

      app.render
      renderer.image_cache_size.should eq(1)
    ensure
      renderer.close
    end
    renderer.image_cache_size.should eq(0)
  end

  it "bakes image tints and reuses the tinted cache entry" do
    root = Crune::Box.new(id: "root", direction: :column, padding: 0.0, background: "#000000")
    root << Crune::Image.new(
      "logo",
      Crune::Pixels.solid(2, 2, Crune::Color.new(255, 255, 255, 255)),
      width: 20.0,
      height: 20.0,
      fit: :fill,
      tint: "#00FF00",
      tint_mode: :replace,
    )

    renderer = Crune::WgpuRenderer.new
    begin
      app = Crune::App.new(root, width: 40, height: 40, renderer: renderer)
      frame = app.render
      frame.pixel(5, 5).should eq(Crune::Color.new(0, 255, 0))
      app.render
      renderer.image_cache_size.should eq(1)
    ensure
      renderer.close
    end
  end

  it "batches quads and images into one ordered pass" do
    root = Crune::Box.new(id: "root", direction: :column, padding: 0.0, background: "#000000")
    root << Crune::Box.new(
      "backdrop",
      position: :absolute,
      top: 0.0,
      left: 0.0,
      width: 40.0,
      height: 40.0,
      background: "#FF0000",
    )
    root << Crune::Image.new(
      "image",
      Crune::Pixels.solid(2, 2, Crune::Color.new(0, 200, 0, 255)),
      position: :absolute,
      top: 10.0,
      left: 10.0,
      width: 20.0,
      height: 20.0,
      fit: :fill,
    )
    root << Crune::Box.new(
      "cover",
      position: :absolute,
      top: 0.0,
      left: 0.0,
      width: 20.0,
      height: 20.0,
      background: "#0000FF",
    )

    renderer = Crune::WgpuRenderer.new
    begin
      app = Crune::App.new(root, width: 40, height: 40, renderer: renderer)
      frame = app.render

      frame.pixel(25, 25).should eq(Crune::Color.new(0, 200, 0))
      frame.pixel(15, 15).should eq(Crune::Color.new(0, 0, 255))
      frame.pixel(35, 35).should eq(Crune::Color.new(255, 0, 0))
    ensure
      renderer.close
    end
  end
end
