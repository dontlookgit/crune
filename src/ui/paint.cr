require "./node"
require "./pixels"

module Crune
  # A rasterized image placed in render-target pixels. `rect` is the visible
  # destination; `source_*` select the normalized sample window inside `pixels`.
  struct ImagePaint
    getter pixels : Pixels
    getter rect : Rect
    getter clip : Rect?
    getter source_x : Float64
    getter source_y : Float64
    getter source_width : Float64
    getter source_height : Float64
    getter opacity : Float64
    getter radius : Float64
    getter tint : Color?
    getter tint_mode : TintMode

    def initialize(
      @pixels : Pixels,
      @rect : Rect,
      @clip : Rect? = nil,
      @source_x : Float64 = 0.0,
      @source_y : Float64 = 0.0,
      @source_width : Float64 = 1.0,
      @source_height : Float64 = 1.0,
      @opacity : Float64 = 1.0,
      @radius : Float64 = 0.0,
      @tint : Color? = nil,
      @tint_mode : TintMode = TintMode::Multiply,
    )
    end

    def self.fit(
      pixels : Pixels,
      destination : Rect,
      fit : ImageFit = ImageFit::Fill,
      *,
      clip : Rect? = nil,
      opacity : Float64 = 1.0,
      radius : Float64 = 0.0,
      tint : Color? = nil,
      tint_mode : TintMode = TintMode::Multiply,
    ) : self
      rect, source_x, source_y, source_width, source_height =
        Pixels.fit_rect(destination, pixels.width, pixels.height, fit)
      new(
        pixels,
        rect,
        clip,
        source_x,
        source_y,
        source_width,
        source_height,
        opacity,
        radius,
        tint,
        tint_mode,
      )
    end

    def with(*, clip : Rect? = @clip) : ImagePaint
      ImagePaint.new(
        @pixels,
        @rect,
        clip,
        @source_x,
        @source_y,
        @source_width,
        @source_height,
        @opacity,
        @radius,
        @tint,
        @tint_mode,
      )
    end

    def with_opacity(value : Float64) : ImagePaint
      ImagePaint.new(
        @pixels,
        @rect,
        @clip,
        @source_x,
        @source_y,
        @source_width,
        @source_height,
        value.clamp(0.0, 1.0),
        @radius,
        @tint,
        @tint_mode,
      )
    end
  end

  # One item in a back-to-front draw list. Both renderers understand each arm.
  alias PaintOp = Quad | ImagePaint

  # Drawing surface passed to `Node#on_paint`, `Canvas`, and `Shape` blocks.
  #
  # Coordinates are **logical** and relative to the node's frame, so a canvas
  # sized 100x100 can draw at `rect(10, 10, 20, 20)` regardless of HiDPI scale.
  # Emitted operations are converted to render-target pixels immediately.
  class Painter
    getter frame : Rect
    getter scale : Float64
    getter clip : Rect?

    @ops : Array(PaintOp)

    def initialize(@frame : Rect, @scale : Float64 = 1.0, @clip : Rect? = nil)
      @ops = [] of PaintOp
    end

    def ops : Array(PaintOp)
      @ops
    end

    def empty? : Bool
      @ops.empty?
    end

    # Node-local logical size.
    def width : Float64
      @scale > 0.0 ? @frame.width / @scale : @frame.width
    end

    def height : Float64
      @scale > 0.0 ? @frame.height / @scale : @frame.height
    end

    # A local rect covering the node's frame (0, 0, width, height).
    def bounds : Rect
      Rect.new(0.0, 0.0, width, height)
    end

    def rect(x : Number, y : Number, w : Number, h : Number, color : Color | String, *, radius : Number = 0.0, stroke : Number = 0.0) : Nil
      add_quad(x.to_f64, y.to_f64, w.to_f64, h.to_f64, Color.parse(color) || Color::TRANSPARENT, radius.to_f64, stroke.to_f64)
    end

    def rect(rect : Rect, color : Color | String, *, radius : Number = 0.0, stroke : Number = 0.0) : Nil
      rect(rect.x, rect.y, rect.width, rect.height, color, radius: radius, stroke: stroke)
    end

    # A filled or stroked circle. `stroke` draws a ring of that width.
    def circle(cx : Number, cy : Number, radius : Number, color : Color | String, *, stroke : Number = 0.0) : Nil
      r = radius.to_f64
      return if r <= 0.0
      add_quad(cx.to_f64 - r, cy.to_f64 - r, r * 2.0, r * 2.0, Color.parse(color) || Color::TRANSPARENT, r, stroke.to_f64)
    end

    # A line segment. Axis-aligned lines emit a single crisp quad; diagonal
    # lines fill a rotated quad polygon with horizontal scanlines.
    def line(x1 : Number, y1 : Number, x2 : Number, y2 : Number, color : Color | String, *, width : Number = 1.0) : Nil
      stroke = Color.parse(color) || Color::TRANSPARENT
      thickness = Math.max(0.0, width.to_f64)
      return if thickness <= 0.0

      ax = x1.to_f64
      ay = y1.to_f64
      bx = x2.to_f64
      by = y2.to_f64

      if (ay - by).abs <= 0.001
        x = Math.min(ax, bx)
        y = ay - thickness / 2.0
        rect(x, y, (ax - bx).abs, thickness, stroke)
      elsif (ax - bx).abs <= 0.001
        x = ax - thickness / 2.0
        y = Math.min(ay, by)
        rect(x, y, thickness, (ay - by).abs, stroke)
      else
        dx = bx - ax
        dy = by - ay
        length = Math.sqrt(dx * dx + dy * dy)
        return if length <= 0.0
        nx = -dy / length * thickness / 2.0
        ny = dx / length * thickness / 2.0
        polygon([
          {ax + nx, ay + ny},
          {bx + nx, by + ny},
          {bx - nx, by - ny},
          {ax - nx, ay - ny},
        ], stroke)
      end
    end

    # Fill an arbitrary simple polygon (even-odd rule) using scanline spans.
    def polygon(points : Enumerable({Float64, Float64}), color : Color | String) : Nil
      fill = Color.parse(color) || Color::TRANSPARENT
      vertices = points.to_a
      return if vertices.size < 3

      physical = vertices.map { |point| {point[0] * @scale + @frame.x, point[1] * @scale + @frame.y} }
      min_y = physical.min_of { |point| point[1] }
      max_y = physical.max_of { |point| point[1] }
      return if max_y - min_y <= 0.0

      row_start = min_y.floor.to_i
      row_end = max_y.ceil.to_i
      (row_start...row_end).each do |row|
        y = row.to_f64 + 0.5
        intersections = [] of Float64

        physical.each_with_index do |point, index|
          next_point = physical[(index + 1) % physical.size]
          y1 = point[1]
          y2 = next_point[1]
          next if (y1 <= y && y2 <= y) || (y1 > y && y2 > y)

          x = point[0] + (y - y1) * (next_point[0] - point[0]) / (y2 - y1)
          intersections << x
        end

        intersections.sort!
        index = 0
        while index + 1 < intersections.size
          left = intersections[index]
          right = intersections[index + 1]
          if right > left
            @ops << Quad.new(Rect.new(left, row.to_f64, right - left, 1.0), fill, @clip)
          end
          index += 2
        end
      end
    end

    # Draw an image. Without a destination rect the image is fitted into the
    # node's content box.
    def image(
      pixels : Pixels,
      destination : Rect? = nil,
      *,
      fit : ImageFit | Symbol | String = ImageFit::Fill,
      opacity : Number = 1.0,
      radius : Number = 0.0,
      tint : Color | String | Nil = nil,
      tint_mode : TintMode | Symbol | String = TintMode::Multiply,
    ) : Nil
      logical = destination || bounds
      physical = Rect.new(
        @frame.x + logical.x * @scale,
        @frame.y + logical.y * @scale,
        logical.width * @scale,
        logical.height * @scale,
      )
      @ops << ImagePaint.fit(
        pixels,
        physical,
        ImageFit.parse(fit),
        clip: @clip,
        opacity: opacity.to_f64.clamp(0.0, 1.0),
        radius: radius.to_f64 * @scale,
        tint: Color.parse(tint),
        tint_mode: TintMode.parse(tint_mode),
      )
    end

    def image(pixels : Pixels, x : Number, y : Number, width : Number, height : Number, **options) : Nil
      image(pixels, Rect.new(x.to_f64, y.to_f64, width.to_f64, height.to_f64), **options)
    end

    private def add_quad(x : Float64, y : Float64, width : Float64, height : Float64, color : Color, radius : Float64, stroke : Float64) : Nil
      return if width <= 0.0 || height <= 0.0 || color.a == 0
      @ops << Quad.new(
        Rect.new(@frame.x + x * @scale, @frame.y + y * @scale, width * @scale, height * @scale),
        color,
        @clip,
        radius * @scale,
        stroke * @scale,
      )
    end
  end

  class Node
    @paint_handlers : Array(Proc(Painter, Nil))?

    # Register a custom drawing callback. Blocks run during rendering, after
    # the node's background, border, and decorations, and before its label.
    # Multiple callbacks may be registered; they run in registration order.
    #
    # ```
    # canvas.on_paint do |p|
    #   p.circle(32, 32, 24, "#2563EB")
    #   p.line(16, 48, 48, 16, "#FFFFFF", width: 2)
    # end
    # ```
    def on_paint(&handler : Painter -> _) : Nil
      callbacks = (@paint_handlers ||= [] of Proc(Painter, Nil))
      callbacks << ->(painter : Painter) {
        handler.call(painter)
        nil
      }
    end

    def paint_callbacks? : Bool
      !@paint_handlers.nil? && !@paint_handlers.not_nil!.empty?
    end

    # Whether `paint_ops` can produce anything. Nodes that override
    # `paint_ops` directly (such as `Image`) override this as well.
    def has_paint_ops? : Bool
      paint_callbacks?
    end

    # Draw operations emitted by `on_paint` for a frame in render-target pixels.
    def paint_ops(frame : Rect, scale : Float64, clip : Rect?) : Array(PaintOp)
      handlers = @paint_handlers
      return [] of PaintOp unless handlers && !handlers.empty?

      painter = Painter.new(frame, scale, clip)
      handlers.each &.call(painter)
      painter.ops
    end
  end
end
