require "./font"

module Crune
  # Process-global font registry.
  #
  # Resolution order:
  # 1. An exact family match.
  # 2. The configured `Fonts.default` family, if registered.
  # 3. A font explicitly registered under the name `"default"`.
  #
  # If none resolve, the caller falls back to `BitmapFont`.
  module Fonts
    @@fonts = Hash(String, Font).new
    @@default_name = "default"

    def self.register(name : String, path : String) : Font
      validate_name!(name)
      font = Font.new(name, path)
      register(name, font)
    end

    def self.register(name : String, font : Font) : Font
      validate_name!(name)
      @@fonts[name] = font
      font
    end

    def self.default=(name : String) : String
      validate_name!(name)
      @@default_name = name
    end

    def self.default : String
      @@default_name
    end

    def self.resolve(family : String, weight : Int32? = nil) : Font?
      if preferred = weight
        ["#{family}:#{preferred}", "#{family}-#{preferred}", "#{family} #{preferred}"].each do |name|
          if font = @@fonts[name]?
            return font
          end
        end
      end

      if font = @@fonts[family]?
        return font
      end

      if font = @@fonts[@@default_name]?
        return font
      end

      @@fonts["default"]?
    end

    def self.names : Array(String)
      @@fonts.keys
    end

    # Intended for isolated tests and tool restarts. Does not free FreeType
    # faces held by the removed Font objects.
    def self.clear : Nil
      @@fonts.clear
      @@default_name = "default"
    end

    private def self.validate_name!(name : String) : Nil
      raise ArgumentError.new("font name must not be empty") if name.empty?
    end
  end
end
