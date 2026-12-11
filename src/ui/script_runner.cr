require "json"
require "./app"

module Crune
  # Executes a deterministic sequence of headless interactions before a
  # screenshot/tree dump. Flow files may be either a JSON array of actions or
  # an object with an `"actions"` array.
  module ScriptRunner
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
        action = raw.as_h
        type =
          (action["type"]? || action["action"]?).try(&.as_s) ||
            raise ArgumentError.new("flow action #{index} is missing a type")

        case type
        when "click"
          app.click(node_id(action, index))
          app.tick
        when "hover"
          app.hover(node_id(action, index))
          app.tick
        when "type"
          input = action["text"]?.try(&.as_s) ||
                  raise ArgumentError.new("flow action #{index} (type) is missing text")
          app.type_text(node_id(action, index), input)
          app.tick
        when "scroll"
          app.scroll(
            node_id(action, index),
            number(action["dy"]?, index, "dy", default: 0.0),
            number(action["dx"]?, index, "dx", default: 0.0),
          )
          app.tick
        when "advance_time"
          seconds = number(action["seconds"]? || action["duration"]?, index, "seconds")
          app.advance_time(seconds.seconds)
        when "key"
          key = action["key"]?.try(&.as_s) || raise ArgumentError.new("flow action #{index} (key) is missing key")
          modifiers = action["modifiers"]?.try(&.as_a).try(&.map(&.as_s)) || [] of String
          app.key_press(key, modifiers, action["node"]?.try(&.as_s) || action["id"]?.try(&.as_s))
          app.tick
        else
          raise ArgumentError.new("unknown flow action #{type.inspect} at index #{index}")
        end
      end

      app.tick
    end

    private def self.node_id(action : Hash(String, JSON::Any), index : Int32) : String
      (action["node"]? || action["id"]? || action["node_id"]?).try(&.as_s) ||
        raise ArgumentError.new("flow action #{index} is missing a node id")
    end

    private def self.number(value : JSON::Any?, index : Int32, name : String, default : Float64? = nil) : Float64
      return default.not_nil! if value.nil? && default
      raise ArgumentError.new("flow action #{index} is missing #{name}") unless value
      value.as_f? || value.as_i?.try(&.to_f64) ||
        raise ArgumentError.new("flow action #{index} has an invalid #{name}")
    end
  end
end
