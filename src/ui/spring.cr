module Crune
  # A damped spring integrated with a deterministic, fixed-size substep.
  #
  # The spring is a value type. Callers that store many springs (such as
  # `App`) must write the stepped value back into their container; `App` does
  # this for you.
  struct Spring
    DEFAULT_STIFFNESS = 170.0
    DEFAULT_DAMPING   =  26.0

    # 240 Hz integration keeps common GUI spring configurations stable.
    SUBSTEP_SECONDS = 1.0 / 240.0

    # Close enough to be indistinguishable from the target. When both
    # thresholds are met the spring snaps to rest so headless fast-forwarding
    # produces an exact final value.
    REST_DISTANCE = 0.001
    REST_VELOCITY =  0.01

    property current : Float64
    property target : Float64
    property velocity : Float64
    property stiffness : Float64
    property damping : Float64

    def initialize(
      @current : Float64 = 0.0,
      @target : Float64 = 0.0,
      @velocity : Float64 = 0.0,
      @stiffness : Float64 = DEFAULT_STIFFNESS,
      @damping : Float64 = DEFAULT_DAMPING,
    )
      validate!
    end

    # Create a spring that starts at `target` and is already at rest.
    def self.at(target : Float64, stiffness : Float64 = DEFAULT_STIFFNESS, damping : Float64 = DEFAULT_DAMPING) : self
      new(current: target, target: target, stiffness: stiffness, damping: damping)
    end

    # Move the target without discarding the spring's current momentum.
    def retarget(target : Float64) : Nil
      @target = target
    end

    def advance(duration : Time::Span) : Nil
      advance(duration.total_seconds)
    end

    # Advance by `seconds` using fixed integration steps. No wall clock is
    # consulted, so identical inputs always produce identical outputs.
    def advance(seconds : Float64) : Nil
      return if seconds <= 0.0

      remaining = seconds
      while remaining > 0.0
        step = Math.min(remaining, SUBSTEP_SECONDS)
        acceleration = @stiffness * (@target - @current) - @damping * @velocity
        @velocity += acceleration * step
        @current += @velocity * step
        remaining -= step
      end

      settle_if_close
    end

    def at_rest? : Bool
      (@current - @target).abs <= REST_DISTANCE && @velocity.abs <= REST_VELOCITY
    end

    # Snap to the target once the visible motion has effectively stopped.
    def settle_if_close : Nil
      if at_rest?
        @current = @target
        @velocity = 0.0
      end
    end

    private def validate! : Nil
      unless @stiffness > 0.0
        raise ArgumentError.new("spring stiffness must be greater than zero")
      end
      unless @damping >= 0.0
        raise ArgumentError.new("spring damping must not be negative")
      end
    end
  end
end
