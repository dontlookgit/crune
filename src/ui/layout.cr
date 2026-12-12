require "./node"
require "./bitmap_font"
require "./text_metrics"

module Crune
  struct Size
    getter width : Float64
    getter height : Float64

    def initialize(@width : Float64 = 0.0, @height : Float64 = 0.0)
    end
  end

  # Interface between the app and any flexbox solver. `YogaLayoutEngine` is the
  # default; `FlexLayout` remains available as a dependency-free compatibility
  # backend. The renderer and app only depend on this contract.
  abstract class LayoutEngine
    abstract def layout(root : Node, viewport : Size) : Nil
  end

  # A deliberately small, dependency-free flexbox-style layout solver.
  #
  # Supported behavior:
  # * `row` and `column` flow
  # * uniform padding and gaps
  # * explicit width/height
  # * cross-axis stretch (CSS `align-items: stretch`) for containers
  # * intrinsic sizes for text, buttons, and nested boxes
  #
  # It intentionally has no C dependency. Margins, flex-grow/shrink, alignment,
  # min/max sizes, absolute positioning, and text wrapping are Yoga-only;
  # percentage sizes remain future backend work.
  class FlexLayout < LayoutEngine
    def layout(root : Node, viewport : Size) : Nil
      width = Math.max(0.0, viewport.width)
      height = Math.max(0.0, viewport.height)
      root.frame = Rect.new(0.0, 0.0, width, height)
      layout_children(root)
    end

    private def layout_children(node : Node) : Nil
      return if node.children.empty?

      padding = node.style.content_inset
      inner_x = node.frame.x + padding
      inner_y = node.frame.y + padding
      inner_width = Math.max(0.0, node.frame.width - padding * 2.0)
      inner_height = Math.max(0.0, node.frame.height - padding * 2.0)

      case node.style.direction
      when FlexDirection::Row
        layout_row(node, inner_x, inner_y, inner_width, inner_height)
      when FlexDirection::Column
        layout_column(node, inner_x, inner_y, inner_width, inner_height)
      end
    end

    private def layout_row(node : Node, inner_x : Float64, inner_y : Float64, inner_width : Float64, inner_height : Float64) : Nil
      cursor = inner_x
      node.children.each_with_index do |child, index|
        cursor += node.style.gap if index > 0
        child_width = child.style.width || intrinsic_width(child, inner_height)
        child_height = child.style.height || inner_height
        width = Math.max(0.0, child_width)
        height = Math.max(0.0, child_height)
        child.frame = Rect.new(cursor, inner_y, width, height)
        cursor += width
        layout_children(child)
      end
    end

    private def layout_column(node : Node, inner_x : Float64, inner_y : Float64, inner_width : Float64, inner_height : Float64) : Nil
      cursor = inner_y
      node.children.each_with_index do |child, index|
        cursor += node.style.gap if index > 0
        child_width = child.style.width || inner_width
        child_height = child.style.height || natural_height(child, child_width)
        width = Math.max(0.0, child_width)
        height = Math.max(0.0, child_height)
        child.frame = Rect.new(inner_x, cursor, width, height)
        cursor += height
        layout_children(child)
      end
    end

    private def intrinsic_width(node : Node, available_height : Float64) : Float64
      if explicit = node.style.width
        return explicit
      end

      padding = node.style.content_inset
      if intrinsic = node.intrinsic_size
        intrinsic[0] + padding * 2.0
      elsif node.draws_label?
        TextMetrics.width(node.measure_text, node.style) + node.label_offset_x + padding * 2.0
      else
        container_intrinsic_width(node, available_height)
      end
    end

    private def container_intrinsic_width(node : Node, available_height : Float64) : Float64
      padding = node.style.content_inset
      return padding * 2.0 if node.children.empty?

      content_width =
        case node.style.direction
        when FlexDirection::Row
          total = 0.0
          node.children.each_with_index do |child, index|
            total += node.style.gap if index > 0
            total += child.style.width || intrinsic_width(child, available_height)
          end
          total
        when FlexDirection::Column
          node.children.max_of do |child|
            child.style.width || intrinsic_width(child, available_height)
          end
        else
          0.0
        end

      content_width + padding * 2.0
    end

    # Natural main-axis size used when a node has no explicit height.
    private def natural_height(node : Node, available_width : Float64) : Float64
      if explicit = node.style.height
        return explicit
      end

      padding = node.style.content_inset
      if intrinsic = node.intrinsic_size
        intrinsic[1] + padding * 2.0
      elsif node.draws_label?
        Math.max(TextMetrics.height(node.measure_text, node.style), node.min_content_height) + padding * 2.0
      else
        container_natural_height(node, available_width)
      end
    end

    private def container_natural_height(node : Node, available_width : Float64) : Float64
      padding = node.style.content_inset
      return padding * 2.0 if node.children.empty?

      width = node.style.width || available_width
      inner_width = Math.max(0.0, width - padding * 2.0)

      content_height =
        case node.style.direction
        when FlexDirection::Column
          total = 0.0
          node.children.each_with_index do |child, index|
            total += node.style.gap if index > 0
            child_width = child.style.width || inner_width
            total += child.style.height || natural_height(child, child_width)
          end
          total
        when FlexDirection::Row
          max_height = 0.0
          node.children.each do |child|
            child_width = child.style.width || inner_width
            height = child.style.height || natural_height(child, child_width)
            max_height = height if height > max_height
          end
          max_height
        else
          0.0
        end

      content_height + padding * 2.0
    end
  end
end
