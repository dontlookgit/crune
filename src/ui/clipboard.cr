require "./pixels"

module Crune
  # One clipboard payload. A native clipboard can expose multiple formats at
  # once; this type keeps the three forms Crune understands.
  struct ClipboardContent
    getter text : String?
    getter image : Pixels?
    getter files : Array(String)?

    def initialize(
      @text : String? = nil,
      @image : Pixels? = nil,
      @files : Array(String)? = nil,
    )
      @files = @files.try(&.dup)
    end

    def self.text(value : String) : self
      new(text: value)
    end

    def self.image(value : Pixels) : self
      new(image: value)
    end

    def self.files(paths : Enumerable(String)) : self
      new(files: paths.to_a)
    end

    def text? : Bool
      !@text.nil?
    end

    def image? : Bool
      !@image.nil?
    end

    def files? : Bool
      value = @files
      !value.nil? && !value.empty?
    end

    def empty? : Bool
      !text? && !image? && !files?
    end

    def summary : String
      parts = [] of String
      parts << "text: #{@text.size} chars" if text = @text
      parts << "image: #{@image.not_nil!.width}x#{@image.not_nil!.height}" if @image
      parts << "files: #{@files.not_nil!.size}" if files = @files
      parts.empty? ? "empty" : parts.join(", ")
    end
  end
end
