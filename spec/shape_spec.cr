require "./spec_helper"

private def rounded_card_root
  root = Crune::Box.new("root")
  root << Crune::Box.new("card", width: 40.0, height: 40.0, background: "#FFFFFF", radius: 12.0)
  root
end

describe Crune::Quad do
  it "computes antialiased rounded-box and ring coverage" do
    rect = Crune::Rect.new(0.0, 0.0, 20.0, 20.0)
    rounded = Crune::Quad.new(rect, Crune::Color::WHITE, nil, 8.0)
    rounded.shaped?.should be_true
    rounded.coverage(10.5, 10.5).should eq(1.0)
    rounded.coverage(0.5, 10.5).should eq(1.0)
    rounded.coverage(0.5, 0.5).should eq(0.0)
    rounded.coverage(2.5, 2.5).should be > 0.0
    rounded.coverage(2.5, 2.5).should be < 1.0

    ring = Crune::Quad.new(rect, Crune::Color::WHITE, nil, 0.0, 2.0)
    ring.coverage(1.0, 10.0).should eq(1.0)
    ring.coverage(10.0, 10.0).should eq(0.0)

    Crune::Quad.new(rect, Crune::Color::WHITE).shaped?.should be_false
  end
end

describe "Rounded rendering" do
  it "rounds corners in the software renderer" do
    frame = Crune::App.new(rounded_card_root, width: 60, height: 60,
      renderer: Crune::SoftwareRenderer.new(Crune::Color::BLACK)).render

    frame.pixel(0, 0).should eq(Crune::Color::BLACK)
    frame.pixel(20, 20).should eq(Crune::Color::WHITE)
    frame.pixel(0, 20).should eq(Crune::Color::WHITE)
    corner = frame.pixel(3, 3)
    corner.r.should be > 0_u8
    corner.r.should be < 255_u8
  end

  it "matches the wgpu renderer within antialiasing tolerance" do
    software = Crune::App.new(rounded_card_root, width: 60, height: 60,
      renderer: Crune::SoftwareRenderer.new(Crune::Color::BLACK)).render
    gpu = Crune::WgpuRenderer.new(Crune::Color::BLACK)
    begin
      hardware = Crune::App.new(rounded_card_root, width: 60, height: 60, renderer: gpu).render
      [{0, 0}, {20, 20}, {0, 20}, {3, 3}, {2, 5}, {39, 39}, {36, 37}].each do |(x, y)|
        (software.pixel(x, y).r.to_i - hardware.pixel(x, y).r.to_i).abs.should be <= 3
      end
    ensure
      gpu.close
    end
  end

  it "renders stroked rounded borders in both renderers" do
    root = Crune::Box.new("root")
    root << Crune::Box.new(
      "ring",
      width: 40.0,
      height: 40.0,
      radius: 12.0,
      border: "#FFFFFF",
      border_width: 2.0,
    )

    software = Crune::App.new(root, width: 60, height: 60,
      renderer: Crune::SoftwareRenderer.new(Crune::Color::BLACK)).render

    software.pixel(0, 20).r.should be > 0_u8
    software.pixel(20, 20).should eq(Crune::Color::BLACK)
    software.pixel(0, 0).should eq(Crune::Color::BLACK)

    gpu = Crune::WgpuRenderer.new(Crune::Color::BLACK)
    begin
      hardware = Crune::App.new(root, width: 60, height: 60, renderer: gpu).render
      [{0, 20}, {20, 20}, {0, 0}, {1, 5}].each do |(x, y)|
        (software.pixel(x, y).r.to_i - hardware.pixel(x, y).r.to_i).abs.should be <= 3
      end
    ensure
      gpu.close
    end
  end
end
