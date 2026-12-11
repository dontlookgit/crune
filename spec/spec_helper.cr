require "spec"
require "../src/crune"

module SpecSupport
  def self.output_dir : String
    path = "/tmp/opencode/crune-spec"
    Dir.mkdir_p(path) unless Dir.exists?(path)
    path
  end
end

Spec.before_each do
  Crune::Fonts.clear
end
