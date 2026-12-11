require "./spec_helper"

describe Crune::FlexLayout do
  it "lays out a column with padding and gaps" do
    root = Crune::Box.new(id: "root", direction: :column, padding: 20.0, gap: 10.0)
    first = Crune::Box.new(id: "first", height: 100.0)
    second = Crune::Box.new(id: "second", height: 50.0)
    root << first << second

    app = Crune::App.new(root, width: 400, height: 300)

    root.frame.should eq(Crune::Rect.new(0.0, 0.0, 400.0, 300.0))
    first.frame.should eq(Crune::Rect.new(20.0, 20.0, 360.0, 100.0))
    second.frame.should eq(Crune::Rect.new(20.0, 130.0, 360.0, 50.0))
  end

  it "lays out a row and stretches children on the cross axis" do
    root = Crune::Box.new(id: "root", direction: :row, padding: 10.0, gap: 5.0)
    first = Crune::Box.new(id: "first", width: 80.0, height: 40.0)
    second = Crune::Box.new(id: "second", width: 120.0)
    root << first << second

    Crune::App.new(root, width: 300, height: 200)

    first.frame.should eq(Crune::Rect.new(10.0, 10.0, 80.0, 40.0))
    second.frame.should eq(Crune::Rect.new(95.0, 10.0, 120.0, 180.0))
  end

  it "measures intrinsic text and button sizes" do
    root = Crune::Box.new(id: "root", direction: :row, padding: 0.0)
    text = Crune::Text.new("text", "Hi", font_scale: 2)
    button = Crune::Button.new("button", "OK", font_scale: 2, padding: 4.0)
    root << text << button

    Crune::App.new(root, width: 300, height: 100)

    # 5px glyph + 1px gap means "Hi" is (2 * 6 - 1) * 2 = 22 px wide.
    text.frame.width.should eq(22.0)
    # "OK" plus horizontal padding on both sides.
    button.frame.width.should eq(22.0 + 8.0)
    # Row children stretch to the row's cross-axis height.
    text.frame.height.should eq(100.0)
    button.frame.height.should eq(100.0)

    column = Crune::Box.new(id: "column", direction: :column)
    column_text = Crune::Text.new("column-text", "Hi", font_scale: 2)
    column_button = Crune::Button.new("column-button", "OK", font_scale: 2, padding: 4.0)
    column << column_text << column_button
    Crune::App.new(column, width: 300, height: 100)

    column_text.frame.height.should eq(14.0)
    column_button.frame.height.should eq(22.0)
  end

  it "measures nested containers from their content" do
    root = Crune::Box.new(id: "root", direction: :column, padding: 12.0, gap: 8.0)
    inset = Crune::Box.new(id: "inset", direction: :column, padding: 6.0, gap: 4.0)
    inset << Crune::Text.new("one", "One", font_scale: 2)
    inset << Crune::Text.new("two", "Two", font_scale: 1)
    root << inset

    Crune::App.new(root, width: 320, height: 200)

    # Text heights are 14 and 7; inset = 6 + 14 + 4 + 7 + 6.
    inset.frame.should eq(Crune::Rect.new(12.0, 12.0, 296.0, 37.0))
    inset.children[0].frame.y.should eq(18.0)
    inset.children[1].frame.y.should eq(36.0)
  end

  it "respects explicit main-axis sizes and lets trailing children overflow" do
    root = Crune::Box.new(id: "root", direction: :column, padding: 5.0, gap: 2.0)
    tall = Crune::Box.new(id: "tall", width: 50.0, height: 120.0)
    root << tall

    Crune::App.new(root, width: 100, height: 40)

    tall.frame.should eq(Crune::Rect.new(5.0, 5.0, 50.0, 120.0))
  end

  it "insets children by border width in the FlexLayout fallback" do
    root = Crune::Box.new(id: "root", direction: :column)
    card = Crune::Box.new(id: "card", width: 60.0, height: 40.0, padding: 2.0, border: "#FFFFFF", border_width: 4.0)
    child = Crune::Box.new(id: "child", height: 10.0)
    card << child
    root << card

    Crune::App.new(root, width: 100, height: 100, layout_engine: Crune::FlexLayout.new, renderer: Crune::SoftwareRenderer.new)

    child.frame.should eq(Crune::Rect.new(6.0, 6.0, 48.0, 10.0))
  end
end
