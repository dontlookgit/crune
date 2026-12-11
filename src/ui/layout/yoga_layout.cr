require "../../bindings/lib_yoga"
require "../layout"
require "../bitmap_font"
require "../text_metrics"

module Crune
  # Heap-backed context attached to a temporary Yoga node. A stable allocation
  # holds the reference to a Crystal node while Yoga is measuring the tree.
  class YogaMeasureContext
    getter node : Node

    def initialize(@node : Node)
    end
  end

  # Intrinsic content measurement shared by the Yoga callback. Yoga adds the
  # node's padding itself, so this returns only the text content size.
  module YogaTextMeasure
    def self.size(
      node : Node,
      available_width : Float32,
      width_mode : LibYoga::YGMeasureMode,
      available_height : Float32,
      height_mode : LibYoga::YGMeasureMode,
    ) : LibYoga::YGSize
      natural_width, natural_height =
        if node.role.in?("text", "button", "text_input")
          {
            TextMetrics.width(node.text_for_render, node.style),
            TextMetrics.height(node.text_for_render, node.style),
          }
        else
          {0.0, 0.0}
        end

      LibYoga::YGSize.new(
        width: constrain(natural_width, available_width, width_mode).to_f32,
        height: constrain(natural_height, available_height, height_mode).to_f32,
      )
    end

    private def self.constrain(natural : Float64, available : Float32, mode : LibYoga::YGMeasureMode) : Float64
      case mode
      when LibYoga::YGMeasureMode::Exactly
        available.to_f64
      when LibYoga::YGMeasureMode::AtMost
        Math.min(natural, available.to_f64)
      else
        natural
      end
    end
  end

  # Non-capturing Proc held in a constant so C always sees a live callback.
  YOGA_MEASURE_CALLBACK = ->(yoga_node : LibYoga::YGNodeRef, available_width : Float32, width_mode : LibYoga::YGMeasureMode, available_height : Float32, height_mode : LibYoga::YGMeasureMode) : LibYoga::YGSize do
    raw_context = LibYoga.node_get_context(yoga_node)
    if raw_context.null?
      LibYoga::YGSize.new(width: 0.0_f32, height: 0.0_f32)
    else
      context = raw_context.as(Pointer(YogaMeasureContext)).value
      YogaTextMeasure.size(context.node, available_width, width_mode, available_height, height_mode)
    end
  end

  # Flexbox layout backed by Meta's Yoga through the C API.
  #
  # A temporary Yoga tree mirrors the widget tree. Measurement callbacks provide
  # intrinsic text and button sizes without duplicating Yoga's layout algorithm.
  # The temporary tree is always released recursively in an `ensure` block.
  class YogaLayoutEngine < LayoutEngine
    def layout(root : Node, viewport : Size) : Nil
      viewport_width = Math.max(0.0, viewport.width).to_f32
      viewport_height = Math.max(0.0, viewport.height).to_f32

      measure_contexts = [] of YogaMeasureContext
      context_pointers = [] of Pointer(YogaMeasureContext)
      yoga_root = LibYoga.node_new

      begin
        build_children(root, yoga_root, measure_contexts, context_pointers)

        # Crune treats the root as the viewport. Explicit root styles are
        # intentionally ignored so screenshots always cover the full viewport.
        LibYoga.node_style_set_width(yoga_root, viewport_width)
        LibYoga.node_style_set_height(yoga_root, viewport_height)
        LibYoga.node_calculate_layout(
          yoga_root,
          viewport_width,
          viewport_height,
          LibYoga::YGDirection::LTR,
        )

        copy_frame(root, yoga_root, 0.0, 0.0)
      ensure
        LibYoga.node_free_recursive(yoga_root) unless yoga_root.null?
        context_pointers.each { |pointer| GC.free(pointer.as(Void*)) }
      end
    end

    private def configure_style(
      node : Node,
      yoga_node : LibYoga::YGNodeRef,
      measure_contexts : Array(YogaMeasureContext),
      context_pointers : Array(Pointer(YogaMeasureContext)),
    ) : Nil
      style = node.style

      flex_direction =
        if style.direction.row?
          LibYoga::YGFlexDirection::Row
        else
          LibYoga::YGFlexDirection::Column
        end

      LibYoga.node_style_set_flex_direction(yoga_node, flex_direction)
      LibYoga.node_style_set_padding(yoga_node, LibYoga::YGEdge::All, style.padding.to_f32)
      LibYoga.node_style_set_margin(yoga_node, LibYoga::YGEdge::All, style.margin.to_f32)
      LibYoga.node_style_set_gap(yoga_node, LibYoga::YGGutter::All, style.gap.to_f32)
      LibYoga.node_style_set_flex_grow(yoga_node, style.flex_grow.to_f32)
      style.width.try { |value| LibYoga.node_style_set_width(yoga_node, value.to_f32) }
      style.height.try { |value| LibYoga.node_style_set_height(yoga_node, value.to_f32) }

      if node.children.empty?
        context = YogaMeasureContext.new(node)
        measure_context = Pointer(YogaMeasureContext).malloc(1)
        measure_context.value = context
        LibYoga.node_set_context(yoga_node, measure_context.as(Void*))
        LibYoga.node_set_measure_func(yoga_node, YOGA_MEASURE_CALLBACK)

        # Keep both the allocation and the Crystal object reachable until after
        # YGNodeFreeRecursive runs.
        measure_contexts << context
        context_pointers << measure_context
      end
    end

    private def build_children(
      node : Node,
      yoga_node : LibYoga::YGNodeRef,
      measure_contexts : Array(YogaMeasureContext),
      context_pointers : Array(Pointer(YogaMeasureContext)),
    ) : Nil
      configure_style(node, yoga_node, measure_contexts, context_pointers)
      node.children.each_with_index do |child, index|
        child_yoga_node = LibYoga.node_new
        LibYoga.node_insert_child(yoga_node, child_yoga_node, LibC::SizeT.new(index))
        build_children(child, child_yoga_node, measure_contexts, context_pointers)
      end
    end

    private def copy_frame(node : Node, yoga_node : LibYoga::YGNodeRef, parent_x : Float64, parent_y : Float64) : Nil
      x = parent_x + LibYoga.node_layout_get_left(yoga_node).to_f64
      y = parent_y + LibYoga.node_layout_get_top(yoga_node).to_f64
      width = Math.max(0.0, LibYoga.node_layout_get_width(yoga_node).to_f64)
      height = Math.max(0.0, LibYoga.node_layout_get_height(yoga_node).to_f64)
      node.frame = Rect.new(x, y, width, height)

      node.children.each_with_index do |child, index|
        child_yoga_node = LibYoga.node_get_child(yoga_node, LibC::SizeT.new(index))
        next if child_yoga_node.null?

        copy_frame(child, child_yoga_node, x, y)
      end
    end
  end
end
