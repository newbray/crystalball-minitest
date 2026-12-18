# frozen_string_literal: true

require "crystalball/minitest/map_generator"

module Crystalball
  module Minitest
    # Wraps Minitest::Test#run so each test's whole lifecycle (setup, body, teardown)
    # is measured by one coverage delta. Prepending keeps `super` intact, and the
    # wrapper is a no-op unless a generator has been started — a normal run is
    # untouched.
    module Hooks
      module TestHooks
        def run
          generator = ::Crystalball::Minitest.generator
          return super unless generator&.started?

          generator.record(self) { super }
        end
      end

      class << self
        def install!
          return false if installed?
          return false unless defined?(::Minitest::Test)

          ::Minitest::Test.prepend(TestHooks)
          @installed = true
        end

        def installed?
          @installed ||= false
        end
      end
    end
  end
end
