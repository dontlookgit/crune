require "../node"
require "../pixels"
require "../paint"

module Crune
  # A raster image leaf. Pixels are decoded up-front, so the same node renders
  # identically headless and on the GPU.
  #
  # ```
  # logo = Crune::Image.new("logo", Crune::Pixels.from_png("logo.png"),
  #   width: 48.0, height: 48.0, fit: :contain)
  # ```
  class Image < Node
    getter pixels : Pixels
    getter fit : ImageFit
    getter opacity : Float64
    getter radius : Float64
    getter tint : Color?
    getter tint_mode : TintMode

    def initialize(
      id : String,
      @pixels : Pixels,
      *,
      fit : ImageFit | Symbol | String = ImageFit::Contain,
      opacity : Number = 1.0,
      radius : Number = 0.0,
      tint : Color | String | Nil = nil,
      tint_mode : TintMode | Symbol | String = TintMode::Multiply,
      **style_options,
    )
      @fit = ImageFit.parse(fit)
      @opacity = opacity.to_f64.clamp(0.0, 1.0)
      @radius = Math.max(0.0, radius.to_f64)
      @tint = Color.parse(tint)
      @tint_mode = TintMode.parse(tint_mode)
      super(id, "image", "", Style.new(**{direction: FlexDirection::Row}.merge(style_options)))
    end

    def self.from_png(id : String, path : String, **options) : self
      new(id, Pixels.from_png(path), **options)
    end

    def self.from_png(id : String, bytes : Bytes, **options) : self
      new(id, Pixels.from_png(bytes), **options)
    end

    # Rasterize an SVG through an installed external tool (`rsvg-convert`,
    # Inkscape, or ImageMagick) and wrap the result. `raster_width`/
    # `raster_height` control the decoded pixel size; style `width`/`height`
    # control the displayed frame.
    def self.from_svg(
      id : String,
      path : String,
      *,
      raster_width : Int32? = nil,
      raster_height : Int32? = nil,
      **options,
    ) : self
      new(id, Pixels.from_svg(path, width: raster_width, height: raster_height), **options)
    end

    def intrinsic_size : {Float64, Float64}?
      {pixels.width.to_f64, pixels.height.to_f64}
    end

    def has_paint_ops? : Bool
      true
    end

    def paint_ops(frame : Rect, scale : Float64, clip : Rect?) : Array(PaintOp)
      inset = style.content_inset * scale
      width = frame.width - inset * 2.0
      height = frame.height - inset * 2.0
      return [] of PaintOp if width <= 0.0 || height <= 0.0

      destination = Rect.new(frame.x + inset, frame.y + inset, width, height)
      ops = [] of PaintOp
      ops << ImagePaint.fit(
        pixels,
        destination,
        fit,
        clip: clip,
        opacity: opacity,
        radius: radius * scale,
        tint: @tint,
        tint_mode: @tint_mode,
      )
      ops
    end
  end

  # A leaf with a custom drawing callback. Coordinates passed to the callback
  # are logical and local to the canvas.
  #
  # ```
  # canvas = Crune::Canvas.new("chart", width: 240.0, height: 120.0)
  # canvas.on_paint do |p|
  #   p.rect(0, 0, p.width, p.height, "#0F172A", radius: 8)
  #   p.line(8, 100, 232, 24, "#38BDF8", width: 3)
  # end
  # ```
  class Canvas < Node
    def initialize(
      id : String,
      *,
      label : String = "",
      width : Float64? = nil,
      height : Float64? = nil,
      **style_options,
    )
      defaults = {direction: FlexDirection::Row, width: width, height: height}
      super(id, "canvas", label, Style.new(**defaults.merge(style_options)))
    end
  end

  # Primitive drawn by `Shape`. `Line` uses the node's `x1/y1/x2/y2` options;
  # `Polygon` uses `points`; the rest fill the node's frame.
  enum ShapeKind
    Rect
    Circle
    Line
    Polygon

    def self.parse(value : ShapeKind | Symbol | String) : self
      case value
      when ShapeKind
        value
      when Symbol
        case value
        when :rect    then Rect
        when :circle  then Circle
        when :line    then Line
        when :polygon then Polygon
        else
          raise ArgumentError.new("invalid shape kind #{value.inspect}; expected :rect, :circle, :line, or :polygon")
        end
      else
        case value.downcase
        when "rect"    then Rect
        when "circle"  then Circle
        when "line"    then Line
        when "polygon" then Polygon
        else
          raise ArgumentError.new("invalid shape kind #{value.inspect}; expected \"rect\", \"circle\", \"line\", or \"polygon\"")
        end
      end
    end
  end

  # A single vector primitive. For icons and simple custom visuals, `Canvas`
  # with `on_paint` covers anything more elaborate.
  class Shape < Node
    getter kind : ShapeKind
    getter shape_color : Color
    getter stroke_width : Float64
    getter corner_radius : Float64
    getter points : Array({Float64, Float64})
    getter x1 : Float64
    getter y1 : Float64
    getter x2 : Float64
    getter y2 : Float64

    def initialize(
      id : String,
      @kind : ShapeKind,
      *,
      color : Color | String,
      stroke : Number = 0.0,
      radius : Number = 0.0,
      points : Enumerable({Float64, Float64}) = [] of {Float64, Float64},
      x1 : Number = 0.0,
      y1 : Number = 0.0,
      x2 : Number = 0.0,
      y2 : Number = 0.0,
      label : String = "",
      **style_options,
    )
      @shape_color = Color.parse(color) || Color::TRANSPARENT
      @stroke_width = Math.max(0.0, stroke.to_f64)
      @corner_radius = Math.max(0.0, radius.to_f64)
      @points = points.to_a
      @x1 = x1.to_f64
      @y1 = y1.to_f64
      @x2 = x2.to_f64
      @y2 = y2.to_f64
      super(id, "shape", label, Style.new(**{direction: FlexDirection::Row}.merge(style_options)))

      on_paint do |painter|
        draw_shape(painter)
      end
    end

    def self.rect(id : String, **options) : self
      new(id, ShapeKind::Rect, **options)
    end

    def self.circle(id : String, **options) : self
      new(id, ShapeKind::Circle, **options)
    end

    # Use `stroke:` for the line thickness (defaults to 1).
    def self.line(id : String, **options) : self
      new(id, ShapeKind::Line, **options)
    end

    def self.polygon(id : String, **options) : self
      new(id, ShapeKind::Polygon, **options)
    end

    private def draw_shape(painter : Painter) : Nil
      case @kind
      when ShapeKind::Rect
        painter.rect(
          painter.bounds,
          @shape_color,
          radius: @corner_radius,
          stroke: @stroke_width,
        )
      when ShapeKind::Circle
        size = Math.min(painter.width, painter.height)
        painter.circle(
          painter.width / 2.0,
          painter.height / 2.0,
          size / 2.0,
          @shape_color,
          stroke: @stroke_width,
        )
      when ShapeKind::Line
        painter.line(@x1, @y1, @x2, @y2, @shape_color, width: @stroke_width <= 0.0 ? 1.0 : @stroke_width)
      when ShapeKind::Polygon
        painter.polygon(@points, @shape_color)
      end
    end
  end
end
