# frozen_string_literal: true

require "test_helper"

# The whole point of this gem is that a Minitest suite can use Crystalball without
# RSpec being loaded into the process. If a future Crystalball release starts
# requiring rspec/core from a file we require, this test fails before CI does.
class NoRspecTest < Minitest::Test
  def test_rspec_is_not_loaded
    assert_nil defined?(::RSpec), "requiring crystalball-minitest must not load RSpec"
  end

  def test_crystalball_rspec_namespace_is_not_loaded
    assert_nil defined?(::Crystalball::RSpec)
  end

  def test_the_pieces_we_use_are_loaded
    assert defined?(::Crystalball::ExampleGroupMap)
    assert defined?(::Crystalball::ExecutionMap)
    assert defined?(::Crystalball::MapStorage::YAMLStorage)
    assert defined?(::Crystalball::MapGenerator::CoverageStrategy::ExecutionDetector)
  end

  def test_crystalball_predictor_is_not_loaded
    # Deliberate: Crystalball::Predictor runs through Crystalball::GitRepo, which is
    # written against the pre-6 git gem. Requiring it would drag that coupling in.
    assert_nil defined?(::Crystalball::Predictor)
    assert_nil defined?(::Crystalball::GitRepo)
  end
end
