require "./spec_helper"

describe "Crune.view" do
  it "rebuilds the tree from state after a click" do
    count = 0
    app = Crune.view("Counter", 300, 200, renderer: Crune::SoftwareRenderer.new) do
      text count.to_s, id: "count"
      button "Add", id: "add" do
        count += 1
      end
      text "Two or more", id: "milestone" if count >= 2
    end

    app.reactive?.should be_true
    app.click("add")
    app.tick
    app.node("count").label.should eq("1")
    app.find_node("milestone").should be_nil

    app.click("add")
    app.tick
    app.node("milestone").label.should eq("Two or more")
    app.focused_node_id.should eq("add")
    app.node("add").focused?.should be_true
  end

  it "keeps text edits, the caret, toggles, and scroll offsets across rebuilds" do
    bumps = 0
    app = Crune.view("Form", 300, 300, renderer: Crune::SoftwareRenderer.new) do
      text "Rebuild #{bumps}", id: "counter"
      text_input "Name", id: "name"
      checkbox "Agree", id: "agree"
      scroll_view id: "list", height: 40.0 do
        5.times { |index| text "Row #{index}", id: "row-#{index}", height: 20.0 }
      end
      button "Bump", id: "bump" do
        bumps += 1
      end
    end

    app.type_text("name", "Ada")
    app.key_press("Left")
    app.tick
    app.click("agree")
    app.tick
    app.scroll("list", 30.0)
    app.tick
    app.click("bump")
    app.tick

    app.node("counter").label.should eq("Rebuild 1")
    input = app.node("name").as(Crune::TextInput)
    input.value.should eq("Ada")
    input.cursor_index.should eq(2)
    app.node("agree").checked_value.should be_true
    app.node("list").scroll_offset_y.should eq(30.0)
  end

  it "lets the view override retained values it changes" do
    draft = "start"
    app = Crune.view("Draft", 300, 200, renderer: Crune::SoftwareRenderer.new) do
      text_input "Draft", id: "draft", value: draft do |value|
        draft = value
      end
      button "Clear", id: "clear" do
        draft = ""
      end
    end

    app.type_text("draft", "!")
    app.tick
    draft.should eq("start!")
    app.node("draft").as(Crune::TextInput).value.should eq("start!")

    app.click("draft")
    app.key_press("Home")
    app.key_press("Right")
    app.tick
    app.type_text("draft", "-")
    app.tick
    draft.should eq("s-tart!")
    app.node("draft").as(Crune::TextInput).cursor_index.should eq(2)

    app.click("clear")
    app.tick
    app.node("draft").as(Crune::TextInput).value.should eq("")
  end

  it "rebuilds on invalidate! and on theme changes" do
    label = "a"
    app = Crune.view("Theme", 300, 200, renderer: Crune::SoftwareRenderer.new) do
      text label, id: "label"
      box id: "card" do
        text "inside", id: "inside"
      end
    end

    label = "b"
    app.tick
    app.node("label").label.should eq("a")

    app.invalidate!
    app.tick
    app.node("label").label.should eq("b")

    app.theme = Crune::Theme.light
    app.theme.should eq(Crune::Theme.light)
    app.node("card").style.background.should eq(Crune::Theme.light.surface)
  end
end
