require "./spec_helper"
require "base64"

private def agent_app
  count = 0
  Crune.view("Agent", 320, 240, renderer: Crune::SoftwareRenderer.new) do
    text "Count #{count}", id: "count"
    button "Add", id: "add" do
      count += 1
    end
    text_input "Name", id: "name"
  end
end

private def rpc(server : Crune::MCPServer, method : String, params : String = "{}", id : Int32 = 1) : JSON::Any
  JSON.parse(server.handle_line(%({"jsonrpc":"2.0","id":#{id},"method":#{method.to_json},"params":#{params}})).not_nil!)
end

private def tool(server : Crune::MCPServer, name : String, arguments : String = "{}") : JSON::Any
  rpc(server, "tools/call", %({"name":#{name.to_json},"arguments":#{arguments}}))["result"]
end

describe Crune::ScriptRunner do
  it "targets selectors, fills inputs, and checks expectations" do
    app = agent_app
    actions = JSON.parse(<<-JSON).as_a
      [
        {"type": "click", "select": "button[label=Add]"},
        {"type": "expect", "node": "count", "label": "Count 1"},
        {"type": "fill", "target": "text_input", "text": "Grace"},
        {"type": "expect", "target": "name", "value": "Grace", "focused": true},
        {"type": "expect", "select": "button", "count": 1},
        {"type": "expect", "node": "missing", "exists": false},
        {"type": "press", "node": "add"},
        {"type": "expect", "node": "add", "label_contains": "Ad", "visible": true},
        {"type": "release"},
        {"type": "resize", "width": 400, "height": 260}
      ]
      JSON
    Crune::ScriptRunner.run(app, actions)

    app.width.should eq(400)
    app.node("add").pressed?.should be_false
  end

  it "reports failed expectations with the action index" do
    app = agent_app
    actions = JSON.parse(%([{"type": "click", "node": "add"}, {"type": "expect", "node": "count", "label": "Count 5"}])).as_a
    expect_raises(Crune::ExpectationFailed, /flow action 1 \(expect\).*"Count 5".*"Count 1"/) do
      Crune::ScriptRunner.run(app, actions)
    end
  end

  it "writes screenshots and compact trees from flows" do
    app = agent_app
    png = File.join(SpecSupport.output_dir, "agent-flow.png")
    tree = File.join(SpecSupport.output_dir, "agent-flow.json")
    actions = JSON.parse(%([{"type": "screenshot", "path": #{png.to_json}}, {"type": "dump_tree", "path": #{tree.to_json}, "compact": true}])).as_a
    Crune::ScriptRunner.run(app, actions)

    File.exists?(png).should be_true
    JSON.parse(File.read(tree))["root"]["id"].should eq("root")
  end
end

describe Crune::CompactTree do
  it "emits frames, values, and active state without styles" do
    app = agent_app
    app.focus("name")
    tree = app.compact_tree
    children = tree["root"]["children"].as_a

    tree["viewport"].as_a.map(&.as_f).should eq([320.0, 240.0])
    name = children.find! { |node| node["id"] == "name" }
    name["value"].should eq("")
    name["state"].as_a.map(&.as_s).should eq(["focused"])
    name["frame"].as_a.size.should eq(4)

    count = children.find! { |node| node["id"] == "count" }
    count.as_h.has_key?("state").should be_false
    count.as_h.has_key?("style").should be_false
  end
end

describe Crune::MCPServer do
  it "performs the handshake and lists tools" do
    server = Crune::MCPServer.new(agent_app)

    init = rpc(server, "initialize", %({"protocolVersion":"2025-06-18"}))
    init["result"]["serverInfo"]["name"].should eq("crune")
    init["result"]["capabilities"]["tools"].as_h.should_not be_nil
    server.handle_line(%({"jsonrpc":"2.0","method":"notifications/initialized"})).should be_nil

    names = rpc(server, "tools/list", id: 2)["result"]["tools"].as_a.map(&.["name"].as_s)
    names.should contain("get_tree")
    names.should contain("click")
    names.should contain("screenshot")
    names.should contain("run_flow")
  end

  it "drives the app through tools and reports failures in-band" do
    app = agent_app
    server = Crune::MCPServer.new(app)

    clicked = tool(server, "click", %({"target":"add"}))
    clicked["isError"]?.should be_nil
    app.node("count").label.should eq("Count 1")
    JSON.parse(clicked["content"][0]["text"].as_s)["focused"].should eq("add")

    tool(server, "query", %({"selector":"button"}))["content"][0]["text"].as_s.should contain(%("id":"add"))
    JSON.parse(tool(server, "get_tree")["content"][0]["text"].as_s)["root"]["id"].should eq("root")

    shot = tool(server, "screenshot")["content"][0]
    shot["type"].should eq("image")
    shot["mimeType"].should eq("image/png")
    String.new(Base64.decode(shot["data"].as_s)[1, 3]).should eq("PNG")

    flow = tool(server, "run_flow", %({"actions":[{"type":"fill","target":"name","text":"Lin"},{"type":"expect","target":"name","value":"Lin"}]}))
    flow["isError"]?.should be_nil

    tool(server, "expect", %({"target":"count","label":"nope"}))["isError"].as_bool.should be_true
    tool(server, "click", %({"target":"#ghost"}))["isError"].as_bool.should be_true
    tool(server, "query", %({"selector":"button:bogus"}))["isError"].as_bool.should be_true
    rpc(server, "no/such/method", id: 9)["error"]["code"].should eq(-32601)
  end

  it "serves newline-delimited requests over IO" do
    input = IO::Memory.new(%({"jsonrpc":"2.0","id":1,"method":"ping"}\n\n{"jsonrpc":"2.0","method":"notifications/initialized"}\n))
    output = IO::Memory.new
    Crune::MCPServer.new(agent_app).serve(input, output)

    output.to_s.should eq(%({"jsonrpc":"2.0","id":1,"result":{}}\n))
  end
end

describe Crune::CLI do
  it "parses agent flags and infers headless mode" do
    options = Crune::CLI.parse("T", 100, 80, ["--screenshot", "a.png", "--compact", "--renderer", "software", "--theme", "light"])
    options.headless_mode?.should be_true
    options.compact?.should be_true
    options.renderer.should be_a(Crune::SoftwareRenderer)
    options.theme.should eq(Crune::Theme.light)

    Crune::CLI.parse("T", 100, 80, ["--mcp"]).headless_mode?.should be_true
    Crune::CLI.parse("T", 100, 80, ["--mcp", "--window"]).headless_mode?.should be_false
    Crune::CLI.parse("T", 100, 80, [] of String).headless_mode?.should be_false
    Crune::CLI.parse("T", 100, 80, ["--width", "320"]).width.should eq(320)
  end
end
