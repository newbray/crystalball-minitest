# frozen_string_literal: true

require "coverage"
require "open3"
require "pathname"

require "crystalball/minitest/requires"
require "crystalball/minitest/example"
require "crystalball/minitest/executor"

module Crystalball
  module Minitest
    # Builds a Crystalball execution map from a Minitest run.
    #
    # Crystalball's own MapGenerator.start! is the one RSpec-bound piece: it installs
    # ::RSpec.configure hooks. Everything it drives — the coverage execution detector,
    # ExecutionMap, YAMLStorage — is framework-agnostic, so this class drives the same
    # parts from Minitest instead. Crystalball is used unmodified.
    class MapGenerator
      class NotStartedError < StandardError; end

      # Crystalball::MapStorage::YAMLStorage.load rebuilds the map with
      # Object.const_get(metadata[:type]), so the metadata must name a real class.
      TYPE = "Crystalball::ExecutionMap"

      attr_reader :storage, :root_path, :version, :map

      def initialize(storage:, root_path: Dir.pwd, version: 1)
        @storage = storage
        @root_path = File.expand_path(root_path)
        @version = version
        @detector = ::Crystalball::MapGenerator::CoverageStrategy::ExecutionDetector.new(@root_path)
        @map = {}
        @baseline = {}
        @started = false
      end

      def started?
        @started
      end

      # @param allow_parallel [Boolean] record even under a parallel executor. Only
      #   correct when the executor is process-based — with threads the map is wrong.
      def start!(allow_parallel: false)
        guard_against_parallel_runs! unless allow_parallel
        Coverage.start unless Coverage.running?

        storage.clear!
        storage.dump(metadata)
        @map = {}
        @baseline = {}
        @started = true
        self
      end

      # Wraps one test's whole lifecycle and records the files whose coverage changed
      # while it ran. Returns the block's value so it can wrap #run transparently.
      #
      # `uid` and `file_path` are derived from the test when not given.
      #
      # The delta is taken against a ZERO baseline, never by scanning the counts.
      #
      # MEASURED on a ~15,000-test suite (3,104 loaded files, 473,705 coverage entries):
      #   * `Coverage.peek_result` copies the whole table: ~17ms a call, so a
      #     before/after pair costs ~34ms per test.
      #   * `Coverage.result(stop: false, clear: true)` returns the table AND resets
      #     the counters: ~7ms a call.
      #   * Scanning the returned counts in Ruby for a positive entry costs ~25ms a
      #     test — MORE than the peek pair it replaced. Comparing the table against a
      #     zeroed baseline of the same shape costs ~2ms, because Array#== is C.
      # So the cost per test is the two `result(clear: true)` calls plus ~3ms, not a
      # full-table Ruby scan.
      def record(test = nil, uid: nil, file_path: nil)
        raise NotStartedError, "call #start! before recording" unless started?

        uid ||= uid_for(test)
        file_path ||= file_path_for(test)

        # The call before the test discards coverage spent between tests; its table is
        # kept only for the SHAPES it contains, zeroed, so a file loaded outside a test
        # is not attributed to this one.
        before = Coverage.result(stop: false, clear: true)
        remember_shape(before)
        result = yield
        after = Coverage.result(stop: false, clear: true)

        used_files = @detector.detect(@baseline, after)
        (@map[uid] ||= []).concat(used_files).uniq!
        result
      end

      # Appends the collected example groups to the storage file opened by #start!.
      def finalize!
        return false unless started?

        @started = false
        return false if map.empty?

        storage.dump(map)
        true
      end

      def metadata
        {type: TYPE, commit: current_commit, timestamp: Time.now.to_i, version: version}
      end

      private

      # A file counts as used when its coverage differs from the cleared table, i.e.
      # when any line has a POSITIVE execution count. `Coverage.result(clear: true)`
      # keeps an untouched file in the table with every count reset to zero
      # (non-executable lines stay nil), so presence is not usage.
      #
      # The zeroed baseline gives that comparison to Array#== instead of a Ruby loop
      # over every line of every file. Shapes are taken from the table captured BEFORE
      # each test, so a file first loaded during a test is reported for that test (it
      # has no baseline entry yet) and compared against its own zeroed shape from then
      # on. A file whose shape changes later (reloaded) compares unequal and is
      # over-reported, which is the safe direction.
      def remember_shape(coverage)
        coverage.each do |path, counts|
          @baseline[path] ||= zero_counts(counts)
        end
      end

      def zero_counts(counts)
        case counts
        when Integer then 0
        when Array then counts.map { |count| zero_counts(count) }
        when Hash then counts.transform_values { |value| zero_counts(value) }
        else counts
        end
      end

      def uid_for(test)
        "#{file_path_for(test)}[#{test.class}##{test.name}]"
      end

      # Minitest does not expose the file a test came from, but the method's source
      # location does — and for an inherited test it correctly points at the file that
      # defines it rather than the subclass.
      def file_path_for(test)
        absolute = test.class.instance_method(test.name).source_location&.first
        raise ArgumentError, "cannot locate the source of #{test.class}##{test.name}" unless absolute

        relative(absolute)
      end

      def relative(path)
        expanded = File.expand_path(path)
        expanded.start_with?("#{root_path}/") ? expanded.sub("#{root_path}/", "") : expanded
      end

      def current_commit
        out, status = Open3.capture2("git", "-C", root_path, "rev-parse", "HEAD", err: File::NULL)
        status.success? ? out.strip : nil
      rescue StandardError
        nil
      end

      def guard_against_parallel_runs!
        return unless Executor.parallel?

        raise ParallelRunError, <<~MESSAGE
          Coverage is process-wide, so a parallel Minitest run attributes each test's
          files to the wrong test. Generate the map with a single worker — call
          Crystalball::Minitest.start_map_generation from test_helper (it serialises the
          executor), or pass allow_parallel: true if the executor is process-based.
        MESSAGE
      end
    end
  end
end
