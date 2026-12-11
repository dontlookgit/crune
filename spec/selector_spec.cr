require "./spec_helper"

private def selector_app
  Crune.app("Selectors", 300, 300, renderer: Crune::SoftwareRenderer.new) do
    column id: "sidebar" do
      button "Save", id: "save"
      button "Save as", id: "save-as"
    end
    text_input "Name", id: "name", value: "Ada"
    checkbox "Agree", id: "agree", checked: true
    button "Off", id: "off", disabled: true
  end
end

describe Crune::Selector do
  it "matches roles, ids, attributes, pseudo-classes, and descendants" do
    app = selector_app

    app.query("button").map(&.id).should eq(%w(save save-as off))
    app.query("#save").map(&.id).should eq(["save"])
    app.query(%(button[label="Save"])).map(&.id).should eq(["save"])
    app.query("[label^=Save]").map(&.id).should eq(%w(save save-as))
    app.query("[label*=as]").map(&.id).should eq(["save-as"])
    app.query("[label$=' as']").map(&.id).should eq(["save-as"])
    app.query("[value=Ada]").map(&.id).should eq(["name"])
    app.query("checkbox:checked").map(&.id).should eq(["agree"])
    app.query("button:disabled").map(&.id).should eq(["off"])
    app.query("button:enabled").size.should eq(2)
    app.query("#sidebar button").size.should eq(2)
    app.query("#sidebar text_input").should be_empty
    app.query("*:visible").size.should be > 5
    app.find!("text_input").id.should eq("name")
    app.query_one("slider").should be_nil
    expect_raises(Crune::NodeNotFoundError) { app.find!("slider") }
  end

  it "rejects malformed selectors" do
    expect_raises(Crune::SelectorError, /unknown pseudo-class/) { Crune::Selector.new("button:bogus") }
    expect_raises(Crune::SelectorError, /unknown attribute/) { Crune::Selector.new("[colour=red]") }
    expect_raises(Crune::SelectorError, /expected \]/) { Crune::Selector.new("[label=open") }
    expect_raises(Crune::SelectorError, /empty selector/) { Crune::Selector.new("  ") }
    expect_raises(Crune::SelectorError, /expected an id/) { Crune::Selector.new("#") }
  end
end
