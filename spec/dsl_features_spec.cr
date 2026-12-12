require "./spec_helper"

describe "DSL feature widgets" do
  it "builds images, canvases, shapes, textareas, virtual lists, and overlays" do
    app = Crune.app(
      title: "Features",
      width: 400,
      height: 400,
      renderer: Crune::SoftwareRenderer.new,
    ) do
      image(
        Crune::Pixels.solid(2, 2, Crune::Color.new(255, 0, 0, 255)),
        id: "logo",
        width: 20.0,
        height: 20.0,
      )
      canvas(id: "art", width: 30.0, height: 30.0) do |painter|
        painter.rect(0, 0, 10, 10, "#00FF00")
      end
      shape :circle, id: "dot", color: "#FF0000", width: 10.0, height: 10.0
      text_area "Notes", id: "notes", value: "hi"
      virtual_list 100, id: "list", row_height: 10.0, height: 50.0 do |ui, index|
        ui.text "Row #{index}", id: "row-#{index}"
      end
      menu [Crune::MenuItem.new("One")], id: "menu" do |_index, _item|
      end
      popup id: "menu-popup", width: 60.0, height: 30.0 do
        text "Popup", id: "popup-text"
      end
      modal id: "dialog", width: 120.0, height: 80.0 do
        text "Modal", id: "modal-text"
      end
    end

    app.node("logo").should be_a(Crune::Image)
    app.node("art").should be_a(Crune::Canvas)
    app.node("dot").should be_a(Crune::Shape)
    app.node("notes").should be_a(Crune::TextArea)
    app.node("list").should be_a(Crune::VirtualList)
    app.node("menu").should be_a(Crune::Menu)
    app.node("menu-popup").as(Crune::Popup).visible.should be_false
    app.node("dialog").as(Crune::Modal).visible.should be_false
    app.node("modal-text").parent.should be(app.node("dialog-panel"))

    frame = app.render
    frame.width.should eq(400)
    app.node("row-0").should be_a(Crune::Text)
  end

  it "routes textarea edits and menu actions through the DSL" do
    changed = nil
    selected = nil
    app = Crune.app(title: "Edits", width: 300, height: 300, renderer: Crune::SoftwareRenderer.new) do
      text_area "Notes", id: "notes" do |value|
        changed = value
      end
      menu [Crune::MenuItem.new("Copy"), Crune::MenuItem.new("Paste")], id: "menu" do |index, item|
        selected = {index, item.label}
      end
    end

    app.type_text("notes", "abc")
    app.tick
    changed.should eq("abc")

    app.node("menu").as(Crune::Menu).open_at(10.0, 10.0)
    app.tick
    app.click("menu-item-1")
    app.tick
    selected.should eq({1, "Paste"})
  end
end
