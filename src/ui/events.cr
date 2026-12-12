module Crune
  # Base type for every interaction accepted by an `App`.
  #
  # Events deliberately carry node IDs or keys instead of platform handles so
  # the same queue can be fed by an OS window, a test, or an agent script.
  abstract class Event
    getter node_id : String?

    def initialize(@node_id : String? = nil)
    end
  end

  # A primary-button click targeting a node.
  class Click < Event
    def initialize(node_id : String)
      super(node_id)
    end
  end

  # Move the pointer over a node. A nil node ID clears all hover state.
  class Hover < Event
    def initialize(node_id : String? = nil)
      super(node_id)
    end
  end

  # The primary pointer button is held down over a node. A nil node ID releases
  # every pressed node. A completed press-and-release is reported as `Click`.
  class Press < Event
    def initialize(node_id : String? = nil)
      super(node_id)
    end
  end

  # A key press. If `node_id` is omitted, the currently focused node receives it.
  class KeyPress < Event
    getter key : String
    getter modifiers : Array(String)

    def initialize(@key : String, @modifiers : Array(String) = [] of String, node_id : String? = nil)
      super(node_id)
    end
  end

  # Mouse-wheel or scripted scrolling. Offsets are in logical pixels.
  class Scroll < Event
    getter dx : Float64
    getter dy : Float64

    def initialize(node_id : String, @dx : Float64 = 0.0, @dy : Float64 = 0.0)
      super(node_id)
    end
  end

  # Text insertion for a focused/targeted TextInput.
  class TypeText < Event
    getter text : String

    def initialize(@text : String, node_id : String? = nil)
      super(node_id)
    end
  end

  # Replace a TextInput's whole value. Used by `App#fill` and agent flows.
  class ReplaceText < Event
    getter text : String

    def initialize(@text : String, node_id : String)
      super(node_id)
    end
  end

  # Update an in-progress IME composition. The target defaults to the focused
  # text input.
  class ImePreedit < Event
    getter text : String

    def initialize(@text : String, node_id : String? = nil)
      super(node_id)
    end
  end

  # Commit a composed IME string into the target (or focused) text input.
  class ImeCommit < Event
    getter text : String

    def initialize(@text : String, node_id : String? = nil)
      super(node_id)
    end
  end

  # Files dropped onto the window. Handled by `App#on_drop` callbacks.
  class Drop < Event
    getter paths : Array(String)

    def initialize(@paths : Array(String))
      super(nil)
    end
  end

  # Update a text input's selection from a pointer drag. Indices are character
  # offsets into the value.
  class SelectText < Event
    getter anchor : Int32
    getter cursor : Int32

    def initialize(node_id : String, @anchor : Int32, @cursor : Int32)
      super(node_id)
    end
  end

  # A small FIFO queue that is completely independent of any windowing system.
  class EventQueue
    include Enumerable(Event)

    @events = Deque(Event).new

    def enqueue(event : Event) : Event
      @events << event
      event
    end

    # Alias for `enqueue`.
    def push(event : Event) : Event
      enqueue(event)
    end

    def dequeue : Event?
      @events.shift?
    end

    # Alias for `dequeue`.
    def pop? : Event?
      dequeue
    end

    def each(& : Event ->) : Nil
      @events.each { |event| yield event }
    end

    def size : Int32
      @events.size
    end

    def empty? : Bool
      @events.empty?
    end

    def clear : Nil
      @events.clear
    end
  end
end
