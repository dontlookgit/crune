require "./spec_helper"

private def dsl_app(theme = Crune::Theme.dark)
  clicked = 0
  status = nil
  name_input = nil

  app = Crune.app(
    "DSL spec",
    420,
    320,
    theme: theme,
    renderer: Crune::SoftwareRenderer.new,
  ) do
    text "Theme gallery", id: "title", font_size: 24
    column id: "card", padding: 12.0, gap: 6.0, background: theme.surface, border: theme.border, border_width: 1.0 do
      status = text "Ready", id: "status", color: theme.text_muted
      row id: "actions", gap: 8.0 do
        button "Count", id: "count" do
          clicked += 1
          status.not_nil!.label = "Clicked #{clicked}"
        end
        button "Secondary", id: "secondary", background: theme.surface_hover, foreground: theme.text
      end
      name_input = text_input "Name", id: "name"
    end
    scroll_view id: "list", height: 50.0, gap: 4.0 do
      text "One"
      text "Two"
    end
    spacer
    text "Custom", id: "custom", color: "#ABCDEF"
  end

  {app, -> { clicked }, status.not_nil!.as(Crune::Text), name_input.not_nil!.as(Crune::TextInput)}
end

describe "Crune.app DSL" do
  it "builds rows, columns, text, buttons, inputs, scroll views, and spacers" do
    app, clicked, status, input = dsl_app

    app.node("root").role.should eq("container")
    app.node("title").as(Crune::Text).label.should eq("Theme gallery")
    app.node("actions").children.map(&.id).should eq(["count", "secondary"])
    app.node("name").as(Crune::TextInput).placeholder.should eq("Name")
    app.node("list").as(Crune::ScrollView).scrollable?.should be_true
    app.node("status").should be(status)

    app.click("count")
    app.tick
    clicked.call.should eq(1)
    status.label.should eq("Clicked 1")
    input.value.should eq("")
  end

  it "applies theme tokens to standard widgets" do
    theme = Crune::Theme.dark
    app, _clicked, _status, _input = dsl_app(theme)

    app.theme.should eq(theme)
    app.node("root").style.background.should eq(theme.background)
    app.node("card").style.background.should eq(theme.surface)
    app.node("card").style.border_color.should eq(theme.border)
    app.node("count").style.background.should eq(theme.primary)
    app.node("name").style.border_color.should eq(theme.border)
    app.node("name").as(Crune::TextInput).placeholder_color.should eq(theme.text_muted)
  end

  it "remaps standard theme colors while preserving custom colors" do
    dark = Crune::Theme.dark
    light = Crune::Theme.light
    app, _clicked, _status, input = dsl_app(dark)

    app.apply_theme(light)

    app.theme.should eq(light)
    app.node("root").style.background.should eq(light.background)
    app.node("title").style.foreground.should eq(light.text)
    app.node("count").style.background.should eq(light.primary)
    app.node("name").style.border_color.should eq(light.border)
    input.placeholder_color.should eq(light.text_muted)
    app.node("custom").style.foreground.should eq(Crune::Color.from_hex("#ABCDEF"))

    app.theme = dark
    app.theme.should eq(dark)
    app.node("root").style.background.should eq(dark.background)
  end

  it "offers dark and light palettes with stable tokens" do
    Crune::Theme.dark.background.should eq(Crune::Color.from_hex("#0B0F17"))
    Crune::Theme.light.background.should eq(Crune::Color.from_hex("#F8FAFC"))
    Crune::Theme.dark.primary.should eq(Crune::Theme.light.primary)
    Crune::Theme.dark.radius.should eq(12.0)
  end

  it "generates deterministic ids for anonymous nodes" do
    app = Crune.app(renderer: Crune::SoftwareRenderer.new) do
      text "One"
      column do
        text "Two"
      end
      button "Go"
    end

    app.node("root").children.map(&.id).should eq(["text-1", "column-2", "button-4"])
    app.node("column-2").children.first.id.should eq("text-3")
  end
end

describe Crune::ScriptRunner do
  it "runs a JSON flow of click, hover, type, scroll, key, and advance_time actions" do
    clicked = 0
    status = nil
    input = nil
    scroll = nil
    result = nil

    app = Crune.app(renderer: Crune::SoftwareRenderer.new) do
      status = text "Idle", id: "status"
      input = text_input "Name", id: "name"
      button "Run", id: "run" do
        clicked += 1
        status.not_nil!.label = "Ran #{clicked}"
      end
      scroll = scroll_view id: "list", height: 30.0, gap: 2.0 do
        text "A"
        text "B"
        text "C"
        text "D"
      end
      result = text "none", id: "result"
    end

    path = File.join(SpecSupport.output_dir, "flow.json")
    File.write(path, <<-JSON)
      {
        "actions": [
          { "type": "hover", "node": "run" },
          { "type": "click", "node": "run" },
          { "type": "type", "node": "name", "text": "Ada" },
          { "type": "key", "node": "name", "key": "Home" },
          { "type": "scroll", "node": "list", "dy": 12 },
          { "type": "advance_time", "seconds": 0.5 }
        ]
      }
      JSON

    Crune::ScriptRunner.run(app, path)

    clicked.should eq(1)
    status.not_nil!.label.should eq("Ran 1")
    app.node("run").hovered?.should be_true
    input.not_nil!.value.should eq("Ada")
    input.not_nil!.cursor_index.should eq(0)
    scroll.not_nil!.scroll_offset_y.should eq(12.0)
    app.time.total_milliseconds.should be >= 500.0
  end

  it "accepts a bare action array and reports malformed flows" do
    app = Crune.app(renderer: Crune::SoftwareRenderer.new) do
      button "Go", id: "go"
    end
    actions = JSON.parse(%([{"type":"click","id":"go"}])).as_a

    Crune::ScriptRunner.run(app, actions)
    app.node("go").state.focused.should be_true

    expect_raises(ArgumentError, /missing a node id/) do
      Crune::ScriptRunner.run(app, JSON.parse(%([{"type":"click"}])).as_a)
    end
    expect_raises(ArgumentError, /unknown flow action/) do
      Crune::ScriptRunner.run(app, JSON.parse(%([{"type":"dance","node":"go"}])).as_a)
    end
  end
end
