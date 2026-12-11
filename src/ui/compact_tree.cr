require "json"
require "./app"
require "./selector"

module Crune
  # A token-efficient view of the laid-out tree for agents. Unlike
  # `TreeSnapshot` it omits styles and default values:
  #
  # ```json
  # {"viewport": [640, 480], "root": {"id": "root", "role": "container",
  #   "frame": [0, 0, 640, 480], "children": [
  #     {"id": "save", "role": "button", "label": "Save",
  #      "frame": [24, 24, 80, 40], "state": ["focused"]}]}}
  # ```
  #
  # Frames are `[x, y, width, height]` rounded to 0.1 logical pixels. `state`
  # lists only active flags. Nodes scrolled or clipped fully out of view are
  # reported as `"hidden": true` without their children.
  module CompactTree
    def self.build(root : Node, viewport : Size) : JSON::Any
      JSON.parse(String.build do |io|
        JSON.build(io) do |json|
          json.object do
            json.field "viewport" do
              json.array do
                json.number round(viewport.width)
                json.number round(viewport.height)
              end
            end
            json.field("root") { write_node(json, root) }
          end
        end
      end)
    end

    private def self.write_node(json : JSON::Builder, node : Node) : Nil
      json.object do
        json.field "id", node.id
        json.field "role", node.role
        json.field "label", node.label unless node.label.empty?
        node.input_value.try { |value| json.field "value", value }
        node.checked_value.try { |value| json.field "checked", value }
        node.progress_value.try { |value| json.field "progress", value.round(4) }
        json.field "frame" do
          json.array do
            json.number round(node.frame.x)
            json.number round(node.frame.y)
            json.number round(node.frame.width)
            json.number round(node.frame.height)
          end
        end

        flags = [] of String
        flags << "focused" if node.focused?
        flags << "hovered" if node.hovered?
        flags << "pressed" if node.pressed?
        flags << "disabled" if node.disabled?
        unless flags.empty?
          json.field "state" do
            json.array { flags.each { |flag| json.string flag } }
          end
        end

        if node.scrollable?
          json.field "scroll" do
            json.object do
              json.field "x", round(node.scroll_offset_x || 0.0)
              json.field "y", round(node.scroll_offset_y || 0.0)
              json.field "content_width", round(node.content_width || 0.0)
              json.field "content_height", round(node.content_height || 0.0)
            end
          end
        end

        if !Selector.visible?(node) && node.parent
          json.field "hidden", true
        elsif !node.children.empty?
          json.field "children" do
            json.array { node.children.each { |child| write_node(json, child) } }
          end
        end
      end
    end

    private def self.round(value : Float64) : Float64
      (value * 10.0).round / 10.0
    end
  end

  class App
    # The laid-out tree in `CompactTree` form.
    def compact_tree : JSON::Any
      layout!
      CompactTree.build(@root, @viewport)
    end
  end
end
