require "json"
require "base64"
require "./app"
require "./script_runner"
require "./compact_tree"

module Crune
  # A Model Context Protocol server that lets an agent drive a running app
  # over stdio (newline-delimited JSON-RPC 2.0).
  #
  # Tools mirror `ScriptRunner` actions (`click`, `type`, `fill`, `key`,
  # `scroll`, `expect`, ...) plus `get_tree`, `query`, `screenshot` (returned
  # inline as a PNG image), and `run_flow`. Every target accepts a node id or a
  # CSS-like `Selector`.
  #
  # ```
  # Crune::MCPServer.new(app).serve # reads STDIN, writes STDOUT
  # ```
  #
  # Example client configuration:
  #
  # ```json
  # {"mcpServers": {"my-app": {"command": "./bin/my_app", "args": ["--mcp"]}}}
  # ```
  class MCPServer
    PROTOCOL_VERSION = "2025-06-18"

    TARGET = {type: "string", description: "Node id, or a selector such as button[label=\"Save\"]"}

    TOOLS = [
      {name: "get_tree", description: "Return the laid-out UI tree. compact (default true) omits styles; selector limits the result to matching subtrees.",
       inputSchema: {type: "object", properties: {compact: {type: "boolean"}, selector: {type: "string"}}}},
      {name: "query", description: "List nodes matching a selector (role, #id, [label=...], [label*=...], :focused, :checked, :disabled, :visible, descendant combinator).",
       inputSchema: {type: "object", properties: {selector: {type: "string"}}, required: ["selector"]}},
      {name: "screenshot", description: "Render the current frame and return it as a PNG image.",
       inputSchema: {type: "object", properties: {} of String => String}},
      {name: "click", description: "Click a node (focuses it and runs its handler).",
       inputSchema: {type: "object", properties: {target: TARGET}, required: ["target"]}},
      {name: "hover", description: "Move the pointer over a node.",
       inputSchema: {type: "object", properties: {target: TARGET}, required: ["target"]}},
      {name: "type", description: "Insert text at the caret of a text input.",
       inputSchema: {type: "object", properties: {target: TARGET, text: {type: "string"}}, required: ["target", "text"]}},
      {name: "fill", description: "Replace a text input's whole value.",
       inputSchema: {type: "object", properties: {target: TARGET, text: {type: "string"}}, required: ["target", "text"]}},
      {name: "key", description: "Press a key (Enter, Tab, Backspace, Left, Space, letters...) on the focused node or a target.",
       inputSchema: {type: "object", properties: {key: {type: "string"}, modifiers: {type: "array", items: {type: "string"}}, target: TARGET}, required: ["key"]}},
      {name: "scroll", description: "Scroll a scroll view. Positive dy reveals lower content.",
       inputSchema: {type: "object", properties: {target: TARGET, dy: {type: "number"}, dx: {type: "number"}}, required: ["target"]}},
      {name: "focus", description: "Move keyboard focus to a node.",
       inputSchema: {type: "object", properties: {target: TARGET}, required: ["target"]}},
      {name: "advance_time", description: "Fast-forward animations and caret blink by N seconds.",
       inputSchema: {type: "object", properties: {seconds: {type: "number"}}, required: ["seconds"]}},
      {name: "resize", description: "Resize the logical viewport.",
       inputSchema: {type: "object", properties: {width: {type: "number"}, height: {type: "number"}}, required: ["width", "height"]}},
      {name: "expect", description: "Assert node properties: label, label_contains, value, checked, progress, focused, hovered, disabled, visible, exists, or count (with select).",
       inputSchema: {type: "object", properties: {target: TARGET, select: {type: "string"}, label: {type: "string"}, label_contains: {type: "string"},
                                                  value: {type: "string"}, checked: {type: "boolean"}, progress: {type: "number"}, focused: {type: "boolean"},
                                                  hovered: {type: "boolean"}, disabled: {type: "boolean"}, visible: {type: "boolean"}, exists: {type: "boolean"},
                                                  count: {type: "number"}}}},
      {name: "run_flow", description: "Run a list of flow actions ({\"type\": \"click\", \"target\": ...}) in order, stopping at the first failure.",
       inputSchema: {type: "object", properties: {actions: {type: "array", items: {type: "object"}}}, required: ["actions"]}},
    ]

    getter app : App

    def initialize(@app : App, @name : String = app.title)
    end

    # Serve requests until the input closes.
    def serve(input : IO = STDIN, output : IO = STDOUT) : Nil
      while line = input.gets
        next if line.strip.empty?
        if response = handle_line(line)
          output.puts response
          output.flush
        end
      end
    end

    # Handle one JSON-RPC message, returning the response line (nil for
    # notifications).
    def handle_line(line : String) : String?
      message = JSON.parse(line)
      request = message.as_h? || return error_response(nil, -32600, "invalid request")
      id = request["id"]?
      method = request["method"]?.try(&.as_s?) || return error_response(id, -32600, "missing method")
      params = request["params"]?.try(&.as_h?) || Hash(String, JSON::Any).new

      result =
        case method
        when "initialize"
          {
            protocolVersion: params["protocolVersion"]?.try(&.as_s?) || PROTOCOL_VERSION,
            capabilities:    {tools: {listChanged: false}},
            serverInfo:      {name: "crune", title: @name, version: VERSION},
            instructions:    "Drive the #{@name} UI. Call get_tree first, target nodes by id or selector, and check outcomes with expect or screenshot.",
          }.to_json
        when "ping"
          "{}"
        when "tools/list"
          {tools: TOOLS}.to_json
        when "tools/call"
          call_tool(params)
        else
          return nil if id.nil? # notifications such as notifications/initialized
          return error_response(id, -32601, "method not found: #{method}")
        end

      return nil if id.nil?
      %({"jsonrpc":"2.0","id":#{id.to_json},"result":#{result}})
    rescue ex : JSON::ParseException
      error_response(nil, -32700, "parse error: #{ex.message}")
    end

    # Run a tool and return an MCP `CallToolResult` as JSON. Tool failures are
    # reported in-band with `isError` so the agent can react.
    def call_tool(params : Hash(String, JSON::Any)) : String
      name = params["name"]?.try(&.as_s?) || return tool_error("missing tool name")
      arguments = params["arguments"]?.try(&.as_h?) || Hash(String, JSON::Any).new

      case name
      when "get_tree"
        tree_text(arguments)
      when "query"
        selector = arguments["selector"]?.try(&.as_s?) || return tool_error("query needs a selector")
        matches = @app.query(selector).map { |node| summary(node) }
        text_result(matches.to_json)
      when "screenshot"
        frame = @app.render
        {content: [
          {type: "image", data: Base64.strict_encode(frame.to_png), mimeType: "image/png"},
          {type: "text", text: "#{frame.width}x#{frame.height} frame"},
        ]}.to_json
      when "run_flow"
        actions = arguments["actions"]?.try(&.as_a?) || return tool_error("run_flow needs an actions array")
        results = actions.map_with_index do |raw, index|
          ScriptRunner.perform(@app, raw.as_h? || raise(ArgumentError.new("action #{index} must be an object")), index)
        end
        text_result({ok: true, steps: results.size, focused: @app.focused_node_id}.to_json)
      when .in?(ScriptRunner::ACTIONS)
        action = arguments.dup
        action["type"] = JSON::Any.new(name)
        result = ScriptRunner.perform(@app, action)
        text_result(with_focus(result))
      else
        tool_error("unknown tool #{name.inspect}")
      end
    rescue ex : ExpectationFailed | NodeNotFoundError | SelectorError | ArgumentError | DuplicateNodeIdError
      tool_error(ex.message || ex.class.name)
    end

    private def tree_text(arguments : Hash(String, JSON::Any)) : String
      compact = arguments["compact"]?.try(&.as_bool?) != false
      if selector = arguments["selector"]?.try(&.as_s?)
        nodes = @app.query(selector)
        json =
          if compact
            nodes.map { |node| CompactTree.build(node, @app.viewport)["root"] }.to_json
          else
            nodes.map { |node| NodeSnapshot.from(node) }.to_json
          end
        return text_result(json)
      end

      text_result(compact ? @app.compact_tree.to_json : @app.tree_snapshot.to_json)
    end

    private def summary(node : Node) : Hash(String, JSON::Any)
      hash = {
        "id"    => JSON::Any.new(node.id),
        "role"  => JSON::Any.new(node.role),
        "label" => JSON::Any.new(node.label),
        "frame" => JSON.parse([node.frame.x, node.frame.y, node.frame.width, node.frame.height].to_json),
      }
      node.input_value.try { |value| hash["value"] = JSON::Any.new(value) }
      node.checked_value.try { |value| hash["checked"] = JSON::Any.new(value) }
      node.progress_value.try { |value| hash["progress"] = JSON::Any.new(value) }
      hash["focused"] = JSON::Any.new(true) if node.focused?
      hash["disabled"] = JSON::Any.new(true) if node.effectively_disabled?
      hash
    end

    private def with_focus(result : JSON::Any) : String
      hash = result.as_h? || return result.to_json
      merged = hash.dup
      merged["focused"] = @app.focused_node_id.try { |id| JSON::Any.new(id) } || JSON::Any.new(nil)
      merged.to_json
    end

    private def text_result(text : String) : String
      {content: [{type: "text", text: text}]}.to_json
    end

    private def tool_error(message : String) : String
      {content: [{type: "text", text: message}], isError: true}.to_json
    end

    private def error_response(id : JSON::Any?, code : Int32, message : String) : String
      %({"jsonrpc":"2.0","id":#{id.to_json},"error":{"code":#{code},"message":#{message.to_json}}})
    end
  end
end
