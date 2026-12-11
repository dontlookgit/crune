require "json"
require "./app"
require "./compact_tree"

module Crune
  # Raised when a flow's `expect` action does not hold.
  class ExpectationFailed < Exception
  end

  # Executes a deterministic sequence of interactions and assertions. Flow
  # files may be either a JSON array of actions or an object with an
  # `"actions"` array. The same actions back the MCP server's tools.
  #
  # Targets: `"node"` (or `"id"`) names a node id; `"select"` is a CSS-like
  # `Selector` (first match); `"target"` is an id if one exists, otherwise a
  # selector.
  module ScriptRunner
    ACTIONS = %w(click hover press release type fill key scroll focus advance_time tick resize screenshot dump_tree expect)

    def self.run(app : App, path : String) : Nil
      root = JSON.parse(File.read(path))
      actions =
        if array = root.as_a?
          array
        else
          hash = root.as_h
          hash["actions"]?.try(&.as_a) || raise ArgumentError.new("script must contain an actions array")
        end

      run(app, actions)
    end

    def self.run(app : App, actions : Array(JSON::Any)) : Nil
      actions.each_with_index do |raw, index|
        perform(app, raw.as_h? || raise(ArgumentError.new("flow action #{index} must be an object")), index)
      end

      app.tick
    end

    # Perform one action and return its JSON result (most actions return
    # `{"ok": true}`; `expect` returns what it checked).
    def self.perform(app : App, action : Hash(String, JSON::Any), index : Int32 = 0) : JSON::Any
      type =
        (action["type"]? || action["action"]?).try(&.as_s?) ||
          raise ArgumentError.new("flow action #{index} is missing a type")

      case type
      when "click"
        app.click(target_id(app, action, index))
        app.tick
      when "hover"
        app.hover(target_id(app, action, index))
        app.tick
      when "press"
        app.press(target_id(app, action, index))
        app.tick
      when "release"
        app.release
        app.tick
      when "type"
        app.type_text(target_id(app, action, index), string(action, "text", index, type))
        app.tick
      when "fill"
        app.fill(target_id(app, action, index), string(action, "text", index, type))
        app.tick
      when "scroll"
        app.scroll(
          target_id(app, action, index),
          number(action["dy"]?, index, "dy", default: 0.0),
          number(action["dx"]?, index, "dx", default: 0.0),
        )
        app.tick
      when "key"
        key = string(action, "key", index, type)
        modifiers = action["modifiers"]?.try(&.as_a?).try(&.map(&.as_s)) || [] of String
        node_id = has_target?(action) ? target_id(app, action, index) : nil
        app.key_press(key, modifiers, node_id)
        app.tick
      when "focus"
        app.focus(target_id(app, action, index))
        app.tick
      when "advance_time"
        seconds = number(action["seconds"]? || action["duration"]?, index, "seconds")
        app.advance_time(seconds.seconds)
      when "tick"
        app.tick
      when "resize"
        app.resize_to(
          number(action["width"]?, index, "width").to_i,
          number(action["height"]?, index, "height").to_i,
        )
        app.tick
      when "screenshot"
        path = string(action, "path", index, type)
        frame = app.screenshot(path)
        return JSON.parse({ok: true, path: path, width: frame.width, height: frame.height}.to_json)
      when "dump_tree"
        path = string(action, "path", index, type)
        if action["compact"]?.try(&.as_bool?)
          directory = File.dirname(path)
          Dir.mkdir_p(directory) unless directory.empty? || Dir.exists?(directory)
          File.write(path, app.compact_tree.to_pretty_json + "\n")
        else
          app.dump_tree(path)
        end
        return JSON.parse({ok: true, path: path}.to_json)
      when "expect"
        return expect(app, action, index)
      else
        raise ArgumentError.new("unknown flow action #{type.inspect} at index #{index}; expected one of #{ACTIONS.join(", ")}")
      end

      JSON.parse(%({"ok":true}))
    end

    # Check node properties. Fields: `count` (number of `select` matches),
    # `exists`, `label`, `label_contains`, `value`, `checked`, `progress`,
    # `focused`, `hovered`, `disabled`, `visible`.
    def self.expect(app : App, action : Hash(String, JSON::Any), index : Int32) : JSON::Any
      app.layout!
      checked = [] of String

      if expected_count = action["count"]?
        selector = action["select"]?.try(&.as_s?) || action["target"]?.try(&.as_s?) ||
                   raise ArgumentError.new("flow action #{index} (expect count) needs a select")
        actual = app.query(selector).size
        expected = number(expected_count, index, "count").to_i
        fail(index, "expected #{expected} match(es) for #{selector.inspect}, found #{actual}") unless actual == expected
        checked << "count"
      end

      node = has_target?(action) ? resolve(app, action, index, required: false) : nil

      if raw_exists = action["exists"]?
        exists = raw_exists.as_bool? || false
        fail(index, "expected #{describe(action)} to #{exists ? "exist" : "not exist"}") unless node.nil? != exists
        checked << "exists"
      end

      remaining = %w(label label_contains value checked progress focused hovered disabled visible).select { |key| action.has_key?(key) }
      unless remaining.empty?
        target = node || fail(index, "no node matches #{describe(action)}")
        remaining.each do |key|
          expected = action[key]
          actual =
            case key
            when "label", "label_contains" then JSON::Any.new(target.label)
            when "value"                   then target.input_value.try { |value| JSON::Any.new(value) } || JSON::Any.new(nil)
            when "checked"                 then target.checked_value.try { |value| JSON::Any.new(value) } || JSON::Any.new(nil)
            when "progress"                then target.progress_value.try { |value| JSON::Any.new(value) } || JSON::Any.new(nil)
            when "focused"                 then JSON::Any.new(target.focused?)
            when "hovered"                 then JSON::Any.new(target.hovered?)
            when "disabled"                then JSON::Any.new(target.effectively_disabled?)
            else                                JSON::Any.new(Selector.visible?(target))
            end

          ok =
            case key
            when "label_contains" then target.label.includes?(expected.as_s)
            when "progress"       then (actual.as_f? || -1.0).round(4) == number(expected, index, key).round(4)
            else                       actual == expected
            end
          fail(index, "expected #{target.id.inspect} #{key} to be #{expected.to_json}, got #{actual.to_json}") unless ok
          checked << key
        end
      end

      fail(index, "expect action has nothing to check") if checked.empty?
      JSON.parse({ok: true, checked: checked}.to_json)
    end

    private def self.fail(index : Int32, message : String) : NoReturn
      raise ExpectationFailed.new("flow action #{index} (expect): #{message}")
    end

    private def self.has_target?(action : Hash(String, JSON::Any)) : Bool
      %w(node id node_id select target).any? { |key| action.has_key?(key) }
    end

    private def self.describe(action : Hash(String, JSON::Any)) : String
      %w(node id node_id select target).each do |key|
        if value = action[key]?
          return "#{key} #{value.to_json}"
        end
      end
      "the target"
    end

    private def self.target_id(app : App, action : Hash(String, JSON::Any), index : Int32) : String
      resolve(app, action, index, required: true).not_nil!.id
    end

    # Resolve `node`/`id`/`node_id` (an id), `select` (a selector), or `target`
    # (an id when one exists, otherwise a selector).
    def self.resolve(app : App, action : Hash(String, JSON::Any), index : Int32, *, required : Bool) : Node?
      if id = (action["node"]? || action["id"]? || action["node_id"]?).try(&.as_s?)
        node = app.find_node(id)
        raise NodeNotFoundError.new(id) if required && node.nil?
        return node
      end

      selector = action["select"]?.try(&.as_s?)
      if selector.nil?
        if target = action["target"]?.try(&.as_s?)
          if node = app.find_node(target)
            return node
          end
          selector = target
        end
      end

      unless selector
        raise ArgumentError.new("flow action #{index} is missing a node id") if required
        return nil
      end

      node = app.query_one(selector)
      raise NodeNotFoundError.new(selector) if required && node.nil?
      node
    end

    private def self.string(action : Hash(String, JSON::Any), key : String, index : Int32, type : String) : String
      action[key]?.try(&.as_s?) || raise ArgumentError.new("flow action #{index} (#{type}) is missing #{key}")
    end

    private def self.number(value : JSON::Any?, index : Int32, name : String, default : Float64? = nil) : Float64
      return default.not_nil! if value.nil? && default
      raise ArgumentError.new("flow action #{index} is missing #{name}") unless value
      value.as_f? || value.as_i64?.try(&.to_f64) ||
        raise ArgumentError.new("flow action #{index} has an invalid #{name}")
    end
  end
end
