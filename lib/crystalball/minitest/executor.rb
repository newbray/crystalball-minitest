# frozen_string_literal: true

module Crystalball
  module Minitest
    class ParallelRunError < StandardError; end

    # Coverage is process-wide, so a threaded Minitest run attributes one test's files
    # to whichever test happened to be running — the map is silently wrong. Map
    # generation therefore has to be single-threaded.
    #
    # Minitest 6 runs two workers by default, so this is not a rare configuration: the
    # entry point serialises the executor, and the generator refuses to start if it is
    # handed a parallel one.
    module Executor
      module_function

      # @return [Integer, nil] worker count when the executor exposes one
      def workers
        executor = current
        return nil if executor.nil?
        return executor.n_threads.to_i if executor.respond_to?(:n_threads)
        return executor.size.to_i if executor.respond_to?(:size)

        nil
      end

      def parallel?
        count = workers
        return count > 1 unless count.nil?

        executor = current
        return false if executor.nil?

        !executor.class.name.to_s.include?("Serial")
      end

      # Only safe before Minitest.run starts the executor — call it from test_helper,
      # not from inside a test. Replacing a running executor leaves the old pool
      # orphaned and the new one unstarted, and Minitest blows up at shutdown.
      def serialize!
        return false unless parallel?

        before = workers
        if defined?(::Minitest::Parallel::Executor)
          ::Minitest.parallel_executor = ::Minitest::Parallel::Executor.new(1)
        elsif defined?(::Minitest::Serial)
          ::Minitest.parallel_executor = ::Minitest::Serial.new
        else
          raise ParallelRunError, "cannot serialise Minitest's executor (#{current.class})"
        end

        warn "crystalball-minitest: Minitest was running #{before || 'several'} workers; forced to 1 " \
             "for map generation so coverage is attributed to the right test."
        true
      end

      def current
        return nil unless defined?(::Minitest)

        ::Minitest.parallel_executor
      end
    end
  end
end
