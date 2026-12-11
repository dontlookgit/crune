require "./node"

module Crune
  # Theme tokens used by the block DSL and application-level theme toggles.
  struct Theme
    getter background : Color
    getter surface : Color
    getter surface_hover : Color
    getter border : Color
    getter primary : Color
    getter text : Color
    getter text_muted : Color
    getter radius : Float64

    def initialize(
      @background : Color,
      @surface : Color,
      @surface_hover : Color,
      @border : Color,
      @primary : Color,
      @text : Color,
      @text_muted : Color,
      @radius : Float64 = 12.0,
    )
    end

    # Corner radius for compact controls (buttons, inputs): two thirds of the
    # container radius.
    def control_radius : Float64
      (radius * 2.0 / 3.0).round
    end

    def self.dark : self
      new(
        background: Color.from_hex("#0B0F17"),
        surface: Color.from_hex("#151B26"),
        surface_hover: Color.from_hex("#1E293B"),
        border: Color.from_hex("#2A3445"),
        primary: Color.from_hex("#2563EB"),
        text: Color.from_hex("#F8FAFC"),
        text_muted: Color.from_hex("#94A3B8"),
        radius: 12.0,
      )
    end

    def self.light : self
      new(
        background: Color.from_hex("#F8FAFC"),
        surface: Color.from_hex("#FFFFFF"),
        surface_hover: Color.from_hex("#F1F5F9"),
        border: Color.from_hex("#CBD5E1"),
        primary: Color.from_hex("#2563EB"),
        text: Color.from_hex("#0F172A"),
        text_muted: Color.from_hex("#64748B"),
        radius: 12.0,
      )
    end
  end
end
