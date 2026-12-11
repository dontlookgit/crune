require "./node"

module Crune
  class SelectorError < Exception
  end

  # A small CSS-like selector for finding nodes by role, id, label, value, and
  # state. Agents use selectors to target widgets without depending on
  # generated IDs.
  #
  # ```text
  # button                      every node whose role is "button"
  # #save                       the node with id "save"
  # button[label="Save"]        a button labelled exactly "Save"
  # [label*=item]               label contains "item" (^= prefix, $= suffix)
  # text_input:focused          the focused text input
  # checkbox:checked            checked checkboxes (:unchecked, :disabled, ...)
  # #sidebar button             buttons anywhere inside #sidebar
  # *:visible                   nodes with a non-empty on-screen area
  # ```
  #
  # Pseudo-classes: `:focused`, `:hovered`, `:pressed`, `:disabled`,
  # `:enabled`, `:checked`, `:unchecked`, `:visible`, `:interactive`.
  class Selector
    PSEUDOS    = %w(focused hovered pressed disabled enabled checked unchecked visible interactive)
    ATTRIBUTES = %w(id role label value)

    # Mutable read position shared by the parsing helpers.
    private class Cursor
      getter pos : Int32 = 0

      def initialize(source : String)
        @chars = source.chars
      end

      def has_next? : Bool
        @pos < @chars.size
      end

      def current_char : Char
        @chars[@pos]? || '\0'
      end

      def next_char : Char
        @pos += 1
        current_char
      end
    end

    private record Attribute, name : String, operator : String, value : String
    private record Compound, role : String?, id : String?, attributes : Array(Attribute), pseudos : Array(String)

    getter source : String

    @compounds : Array(Compound)

    def initialize(@source : String)
      @compounds = parse(@source)
      raise SelectorError.new("empty selector") if @compounds.empty?
    end

    def self.parse(source : String) : self
      new(source)
    end

    # All matching nodes under (and including) `root`, in document order.
    def match_all(root : Node) : Array(Node)
      matches = [] of Node
      root.each_node { |node| matches << node if matches?(node) }
      matches
    end

    def match_first(root : Node) : Node?
      root.each_node { |node| return node if matches?(node) }
      nil
    end

    # True when the last compound matches `node` and every earlier compound
    # matches some ancestor, in order (CSS descendant combinator).
    def matches?(node : Node) : Bool
      return false unless compound_matches?(@compounds.last, node)

      index = @compounds.size - 2
      ancestor = node.parent
      while index >= 0 && ancestor
        index -= 1 if compound_matches?(@compounds[index], ancestor)
        ancestor = ancestor.parent
      end
      index < 0
    end

    def to_s(io : IO) : Nil
      io << @source
    end

    private def compound_matches?(compound : Compound, node : Node) : Bool
      if role = compound.role
        return false unless role == "*" || node.role == role
      end
      if id = compound.id
        return false unless node.id == id
      end
      compound.attributes.each do |attribute|
        return false unless attribute_matches?(attribute, node)
      end
      compound.pseudos.each do |pseudo|
        return false unless pseudo_matches?(pseudo, node)
      end
      true
    end

    private def attribute_matches?(attribute : Attribute, node : Node) : Bool
      actual =
        case attribute.name
        when "id"    then node.id
        when "role"  then node.role
        when "label" then node.label
        else              node.input_value || node.progress_value.try(&.to_s) || node.checked_value.try(&.to_s)
        end
      return false unless actual

      expected = attribute.value
      case attribute.operator
      when "="  then actual == expected
      when "*=" then actual.includes?(expected)
      when "^=" then actual.starts_with?(expected)
      when "$=" then actual.ends_with?(expected)
      else           false
      end
    end

    private def pseudo_matches?(pseudo : String, node : Node) : Bool
      case pseudo
      when "focused"     then node.focused?
      when "hovered"     then node.hovered?
      when "pressed"     then node.pressed?
      when "disabled"    then node.effectively_disabled?
      when "enabled"     then !node.effectively_disabled?
      when "checked"     then node.checked_value == true
      when "unchecked"   then node.checked_value == false
      when "interactive" then node.interactive?
      when "visible"     then Selector.visible?(node)
      else                    false
      end
    end

    # A node is visible when its frame has area and overlaps its clip.
    def self.visible?(node : Node) : Bool
      return false if node.frame.empty?
      clip = node.clip
      clip.nil? || !node.frame.intersect(clip).empty?
    end

    private def parse(source : String) : Array(Compound)
      reader = Cursor.new(source)
      compounds = [] of Compound
      loop do
        skip_spaces(reader)
        break unless reader.has_next?
        compounds << parse_compound(reader)
      end
      compounds
    end

    private def parse_compound(reader : Cursor) : Compound
      role = nil
      id = nil
      attributes = [] of Attribute
      pseudos = [] of String

      if reader.current_char == '*'
        role = "*"
        reader.next_char
      elsif identifier_char?(reader.current_char)
        role = read_identifier(reader)
      end

      while reader.has_next? && !reader.current_char.whitespace?
        case reader.current_char
        when '#'
          reader.next_char
          id = read_identifier(reader)
          raise SelectorError.new("expected an id after # in #{@source.inspect}") if id.empty?
        when '['
          attributes << parse_attribute(reader)
        when ':'
          reader.next_char
          pseudo = read_identifier(reader)
          unless PSEUDOS.includes?(pseudo)
            raise SelectorError.new("unknown pseudo-class :#{pseudo} in #{@source.inspect}; expected one of #{PSEUDOS.join(", ")}")
          end
          pseudos << pseudo
        else
          raise SelectorError.new("unexpected #{reader.current_char.inspect} at #{reader.pos} in #{@source.inspect}")
        end
      end

      if role.nil? && id.nil? && attributes.empty? && pseudos.empty?
        raise SelectorError.new("invalid selector #{@source.inspect}")
      end
      Compound.new(role, id, attributes, pseudos)
    end

    private def parse_attribute(reader : Cursor) : Attribute
      reader.next_char # [
      skip_spaces(reader)
      name = read_identifier(reader)
      unless ATTRIBUTES.includes?(name)
        raise SelectorError.new("unknown attribute [#{name}] in #{@source.inspect}; expected one of #{ATTRIBUTES.join(", ")}")
      end
      skip_spaces(reader)

      operator = String.build do |io|
        while reader.has_next? && reader.current_char.in?('*', '^', '$', '=')
          io << reader.current_char
          reader.next_char
        end
      end
      unless operator.in?("=", "*=", "^=", "$=")
        raise SelectorError.new("expected =, *=, ^=, or $= after [#{name} in #{@source.inspect}")
      end
      skip_spaces(reader)

      value =
        if reader.current_char.in?('"', '\'')
          quote = reader.current_char
          reader.next_char
          String.build do |io|
            while reader.has_next? && reader.current_char != quote
              if reader.current_char == '\\' && reader.has_next?
                reader.next_char
              end
              io << reader.current_char
              reader.next_char
            end
            raise SelectorError.new("unterminated string in #{@source.inspect}") unless reader.has_next?
            reader.next_char
          end
        else
          String.build do |io|
            while reader.has_next? && reader.current_char != ']'
              io << reader.current_char
              reader.next_char
            end
          end.strip
        end

      skip_spaces(reader)
      raise SelectorError.new("expected ] in #{@source.inspect}") unless reader.has_next? && reader.current_char == ']'
      reader.next_char
      Attribute.new(name, operator, value)
    end

    private def read_identifier(reader : Cursor) : String
      String.build do |io|
        while reader.has_next? && identifier_char?(reader.current_char)
          io << reader.current_char
          reader.next_char
        end
      end
    end

    private def identifier_char?(char : Char) : Bool
      char.alphanumeric? || char.in?('_', '-', '.')
    end

    private def skip_spaces(reader : Cursor) : Nil
      while reader.has_next? && reader.current_char.whitespace?
        reader.next_char
      end
    end
  end
end
