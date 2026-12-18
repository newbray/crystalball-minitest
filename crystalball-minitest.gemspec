# frozen_string_literal: true

require_relative "lib/crystalball/minitest/version"

Gem::Specification.new do |spec|
  spec.name = "crystalball-minitest"
  spec.version = Crystalball::Minitest::VERSION
  spec.authors = ["Chris Bray"]
  spec.summary = "Minitest adapter for Crystalball regression test selection"
  spec.description = <<~DESC
    Generates a Crystalball execution map from a Minitest run and predicts which test
    files a change affects. It uses Crystalball's framework-agnostic pieces — the
    coverage execution detector, the execution map and its YAML storage — and never
    loads RSpec, so Crystalball itself needs no modification. Crystalball's own
    predictor is deliberately NOT used: it runs through Crystalball::GitRepo, which is
    written against the pre-6 git gem and raises on a current Ruby.
  DESC
  spec.homepage = "https://github.com/newbray/crystalball-minitest"
  spec.license = "MIT"
  # The lowest version CI actually runs the suite on. The published crystalball 0.7.0
  # cannot load a map on Psych 4 (Ruby 3.1+) at all, so nothing below 3.1 is meaningful.
  spec.required_ruby_version = ">= 3.1"

  spec.files = Dir["lib/**/*.rb", "bin/*", "README.md", "LICENSE"]
  spec.require_paths = ["lib"]
  spec.bindir = "bin"
  spec.executables = ["crystalball-minitest-predict"]

  spec.metadata = {
    "homepage_uri" => spec.homepage,
    "bug_tracker_uri" => "#{spec.homepage}/issues",
    "rubygems_mfa_required" => "true"
  }

  spec.add_dependency "crystalball", ">= 0.7.0"
  spec.add_dependency "minitest", ">= 5.0"
end
