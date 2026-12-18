# frozen_string_literal: true

# `require "crystalball"` is NOT safe in a Minitest suite: lib/crystalball.rb requires
# crystalball/rspec/prediction_builder and crystalball/rspec/runner, and the runner
# requires "rspec/core". Loading RSpec into a Minitest process is exactly what this
# gem exists to avoid.
#
# What we take from Crystalball is the framework-agnostic machinery: the execution
# map, its YAML storage, and the coverage strategy's execution detector. Requiring
# these files directly gives us that without RSpec and without patching the gem.
#
# Crystalball's files are not individually self-sufficient — execution_map.rb and
# example_group_map.rb call `extend Forwardable` without requiring it — so the
# prerequisites are required here first.
#
# Deliberately NOT required:
#   * crystalball/logging      — its #config calls Crystalball::RSpec::Runner.config
#   * crystalball/predictor    — see Predictor: it is coupled to Crystalball::GitRepo
#   * crystalball/git_repo       and the git gem's pre-6 API (Git.open used to return
#   * crystalball/source_diff    Git::Base; in git 6 it returns Git::Repository, so the
#                                gem's merge_base extension no longer applies)
require "coverage"
require "forwardable"
require "pathname"
require "yaml"

module Crystalball
  module Minitest
    # Files required from Crystalball. Kept explicit so a Crystalball upgrade that
    # moves one of them fails loudly here rather than silently at runtime.
    REQUIRED_FILES = %w[
      crystalball/example_group_map
      crystalball/execution_map
      crystalball/map_generator/helpers/path_filter
      crystalball/map_generator/coverage_strategy/execution_detector
      crystalball/map_storage/yaml_storage
    ].freeze
  end
end

Crystalball::Minitest::REQUIRED_FILES.each { |file| require file }
