require "./spec_helper"

describe "Node tree mutation" do
  it "inserts, removes, detaches, and replaces children" do
    root = Crune::Box.new("root")
    a = Crune::Box.new("a")
    b = Crune::Box.new("b")
    c = Crune::Box.new("c")
    root << a << c
    root.insert(1, b)
    root.children.map(&.id).should eq(%w(a b c))

    root.remove(b).should be_true
    b.parent.should be_nil
    root.remove(b).should be_false

    c.detach
    c.parent.should be_nil
    root.children.map(&.id).should eq(["a"])

    root.replace_children([c, b])
    root.children.map(&.id).should eq(%w(c b))
    a.parent.should be_nil

    expect_raises(IndexError) { root.insert(5, Crune::Box.new("d")) }
  end

  it "requires detaching before moving a node to another parent" do
    root = Crune::Box.new("root")
    left = Crune::Box.new("left")
    right = Crune::Box.new("right")
    child = Crune::Box.new("child")
    root << left << right
    left << child

    expect_raises(ArgumentError, /already has a parent/) { right << child }
    child.detach
    right << child
    child.parent.should be(right)
  end

  it "re-lays out, re-indexes, and rejects duplicate ids after mutation" do
    root = Crune::Box.new("root", direction: :column)
    app = Crune::App.new(root, width: 100, height: 100, renderer: Crune::SoftwareRenderer.new)

    added = Crune::Box.new("added", height: 20.0)
    root << added
    app.node("added").should be(added)
    app.tick
    added.frame.height.should eq(20.0)

    root.remove(added)
    app.find_node("added").should be_nil

    root << Crune::Box.new("twin") << Crune::Box.new("twin")
    expect_raises(Crune::DuplicateNodeIdError) { app.tick }
  end

  it "drops queued events and focus for removed nodes" do
    root = Crune::Box.new("root")
    button = Crune::Button.new("go", "Go")
    clicks = 0
    button.on_click { clicks += 1 }
    root << button
    app = Crune::App.new(root, width: 100, height: 100, renderer: Crune::SoftwareRenderer.new)

    app.focus("go")
    app.click("go")
    root.remove(button)
    app.tick

    clicks.should eq(0)
    app.focused_node_id.should be_nil
  end
end
