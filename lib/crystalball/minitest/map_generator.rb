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
        @started = true
        self
      end

      # Wraps one test's whole lifecycle and records the files whose coverage changed
      # while it ran. Returns the block's value so it can wrap #run transparently.
      #
      # `uid` and `file_path` are derived from the test when not given.
      def record(test = nil, uid: nil, file_path: nil)
        raise NotStartedError, "call #start! before recording" unless started?

        uid ||= uid_for(test)
        file_path ||= file_path_for(test)

        before = Coverage.peek_result
        result = yield
        after = Coverage.peek_result

        used_files = @detector.detect(before, after)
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
