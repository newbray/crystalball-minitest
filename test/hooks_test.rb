# frozen_string_literal: true

require "test_helper"

class HooksTest < Minitest::Test
  class RecordingGenerator
    attr_reader :recorded

    def initialize(started: true)
      @started = started
      @recorded = []
    end

    def started?
      @started
    end

    def record(test)
      @recorded << test
      yield
    end
  end

  class FakeTest
    def run
      :ran
    end
  end

  def teardown
    Crystalball::Minitest.generator = nil
  end

  def test_a_started_generator_wraps_run
    generator = RecordingGenerator.new
    Crystalball::Minitest.generator = generator
    test = hooked_fake_test

    assert_equal :ran, test.run
    assert_equal [test], generator.recorded
  end

  def test_no_generator_leaves_run_untouched
    Crystalball::Minitest.generator = nil

    assert_equal :ran, hooked_fake_test.run
  end

  def test_a_generator_that_is_not_started_leaves_run_untouched
    generator = RecordingGenerator.new(started: false)
    Crystalball::Minitest.generator = generator

    assert_equal :ran, hooked_fake_test.run
    assert_empty generator.recorded
  end

  def test_install_prepends_the_hook_to_minitest_test
    Crystalball::Minitest::Hooks.install! # no-op when another test already installed it

    assert_includes Minitest::Test.ancestors, Crystalball::Minitest::Hooks::TestHooks
  end

  def test_install_is_idempotent
    Crystalball::Minitest::Hooks.install!

    assert_equal false, Crystalball::Minitest::Hooks.install!
  end

  private

  def hooked_fake_test
    FakeTest.new.tap { |test| test.singleton_class.prepend(Crystalball::Minitest::Hooks::TestHooks) }
  end
end
