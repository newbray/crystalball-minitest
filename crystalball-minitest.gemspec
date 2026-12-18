# frozen_string_literal: true

require_relative "lib/crystalball/minitest/version"

Gem::Specification.new do |spec|
  spec.name = "crystalball-minitest"
  spec.version = Crystalball::Minitest::VERSION
  spec.authors = ["Chris Bray"]
  spec.summary = "Minitest adapter for Crystalball regression test selection"
  spec.description = <<~DESC
    Generates a Crystalball execution map from a Minitest run and predicts which test
    files a change affects. It uses Crystalball's framework-agnostic pieces (coverage
    strategy, execution map, YAML storage, predictor) and never loads RSpec, so
    Crystalball itself needs no modification.
  DESC
  spec.homepage = "https://github.com/newbray/crystalball-minitest"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 2.7"

  spec.files = Dir["lib/**/*.rb", "bin/*", "README.md", "LICENSE"]
  spec.require_paths = ["lib"]
  spec.bindir = "bin"
  spec.executables = ["crystalball-minitest-predict"]

  spec.add_dependency "crystalball", ">= 0.7.0"
  spec.add_dependency "minitest", ">= 5.0"
end
