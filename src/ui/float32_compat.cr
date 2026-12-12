# Crystal 1.18's `Float32#abs` returns `Float64`, which breaks the Float32
# geometry in the pure-Crystal nanosvg shard. Keep the mathematically expected
# type until the standard library behavior is fixed.
{% if compare_versions(Crystal::VERSION, "1.19.0") < 0 %}
  struct Float32
    def abs : Float32
      self < 0.0f32 ? -self : self
    end
  end
{% end %}
