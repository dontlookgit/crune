# Minimal Crystal FFI for Meta's Yoga flexbox engine.
#
# The library is linked by name so distro packages (`libyoga-dev`) and a local
# CMake install both work. Yoga's distribution is commonly a static C++ archive,
# so the C++ runtime and libm must appear after `-lyogacore` on the linker
# command line. Crystal emits `@[Link]` annotations in reverse order; therefore
# `yogacore` is listed last here.
@[Link("stdc++")]
@[Link("m")]
@[Link("yogacore")]
lib LibYoga
  type YGNodeRef = Void*

  # C enums are 32-bit ints on the platforms supported by this shard.
  enum YGEdge : Int32
    Left       = 0
    Top        = 1
    Right      = 2
    Bottom     = 3
    Start      = 4
    End        = 5
    Horizontal = 6
    Vertical   = 7
    All        = 8
  end

  enum YGFlexDirection : Int32
    Column        = 0
    ColumnReverse = 1
    Row           = 2
    RowReverse    = 3
  end

  enum YGAlign : Int32
    Auto         = 0
    FlexStart    = 1
    Center       = 2
    FlexEnd      = 3
    Stretch      = 4
    Baseline     = 5
    SpaceBetween = 6
    SpaceAround  = 7
    SpaceEvenly  = 8
  end

  enum YGJustify : Int32
    FlexStart    = 0
    Center       = 1
    FlexEnd      = 2
    SpaceBetween = 3
    SpaceAround  = 4
    SpaceEvenly  = 5
  end

  enum YGPositionType : Int32
    Static   = 0
    Relative = 1
    Absolute = 2
  end

  enum YGWrap : Int32
    NoWrap      = 0
    Wrap        = 1
    WrapReverse = 2
  end

  enum YGGutter : Int32
    Column = 0
    Row    = 1
    All    = 2
  end

  enum YGDirection : Int32
    Inherit = 0
    LTR     = 1
    RTL     = 2
  end

  enum YGMeasureMode : Int32
    Undefined = 0
    Exactly   = 1
    AtMost    = 2
  end

  struct YGSize
    width : Float32
    height : Float32
  end

  # Called by Yoga when it needs the intrinsic size of a leaf node. Yoga adds
  # the node's padding after this callback returns, so only content size belongs
  # in `YGSize`.
  alias YGMeasureFunc = (YGNodeRef, Float32, YGMeasureMode, Float32, YGMeasureMode) -> YGSize

  # Core tree lifecycle.
  fun node_new = YGNodeNew : YGNodeRef
  fun node_free_recursive = YGNodeFreeRecursive(node : YGNodeRef) : Void
  fun node_insert_child = YGNodeInsertChild(node : YGNodeRef, child : YGNodeRef, index : LibC::SizeT) : Void
  fun node_get_child_count = YGNodeGetChildCount(node : YGNodeRef) : LibC::SizeT
  fun node_get_child = YGNodeGetChild(node : YGNodeRef, index : LibC::SizeT) : YGNodeRef

  # Measurement and context used to get intrinsic text/button sizes.
  fun node_set_measure_func = YGNodeSetMeasureFunc(node : YGNodeRef, measure_func : YGMeasureFunc) : Void
  fun node_set_context = YGNodeSetContext(node : YGNodeRef, context : Void*) : Void
  fun node_get_context = YGNodeGetContext(node : YGNodeRef) : Void*

  # Style setters used by Crune's Style model.
  fun node_style_set_flex_direction = YGNodeStyleSetFlexDirection(node : YGNodeRef, flex_direction : YGFlexDirection) : Void
  fun node_style_set_width = YGNodeStyleSetWidth(node : YGNodeRef, width : Float32) : Void
  fun node_style_set_height = YGNodeStyleSetHeight(node : YGNodeRef, height : Float32) : Void
  fun node_style_set_flex_grow = YGNodeStyleSetFlexGrow(node : YGNodeRef, flex_grow : Float32) : Void
  fun node_style_set_padding = YGNodeStyleSetPadding(node : YGNodeRef, edge : YGEdge, padding : Float32) : Void
  fun node_style_set_margin = YGNodeStyleSetMargin(node : YGNodeRef, edge : YGEdge, margin : Float32) : Void
  fun node_style_set_border = YGNodeStyleSetBorder(node : YGNodeRef, edge : YGEdge, border : Float32) : Void
  fun node_style_set_flex_shrink = YGNodeStyleSetFlexShrink(node : YGNodeRef, flex_shrink : Float32) : Void
  fun node_style_set_flex_wrap = YGNodeStyleSetFlexWrap(node : YGNodeRef, wrap : YGWrap) : Void
  fun node_style_set_min_width = YGNodeStyleSetMinWidth(node : YGNodeRef, value : Float32) : Void
  fun node_style_set_max_width = YGNodeStyleSetMaxWidth(node : YGNodeRef, value : Float32) : Void
  fun node_style_set_min_height = YGNodeStyleSetMinHeight(node : YGNodeRef, value : Float32) : Void
  fun node_style_set_max_height = YGNodeStyleSetMaxHeight(node : YGNodeRef, value : Float32) : Void
  fun node_style_set_align_items = YGNodeStyleSetAlignItems(node : YGNodeRef, align : YGAlign) : Void
  fun node_style_set_align_self = YGNodeStyleSetAlignSelf(node : YGNodeRef, align : YGAlign) : Void
  fun node_style_set_justify_content = YGNodeStyleSetJustifyContent(node : YGNodeRef, justify : YGJustify) : Void
  fun node_style_set_position_type = YGNodeStyleSetPositionType(node : YGNodeRef, position_type : YGPositionType) : Void
  fun node_style_set_position = YGNodeStyleSetPosition(node : YGNodeRef, edge : YGEdge, position : Float32) : Void
  fun node_style_set_gap = YGNodeStyleSetGap(node : YGNodeRef, gutter : YGGutter, gap : Float32) : Void

  # Layout calculation and result accessors.
  fun node_calculate_layout = YGNodeCalculateLayout(node : YGNodeRef, available_width : Float32, available_height : Float32, owner_direction : YGDirection) : Void
  fun node_layout_get_left = YGNodeLayoutGetLeft(node : YGNodeRef) : Float32
  fun node_layout_get_top = YGNodeLayoutGetTop(node : YGNodeRef) : Float32
  fun node_layout_get_width = YGNodeLayoutGetWidth(node : YGNodeRef) : Float32
  fun node_layout_get_height = YGNodeLayoutGetHeight(node : YGNodeRef) : Float32
end
