# frozen_string_literal: true

require "fileutils"
require "pathname"
require "socket"

require "crystalball/minitest/version"
require "crystalball/minitest/requires"
require "crystalball/minitest/example"
require "crystalball/minitest/executor"
require "crystalball/minitest/map_generator"
require "crystalball/minitest/hooks"
require "crystalball/minitest/predictor"

module Crystalball
  module Minitest
    class << self
      attr_accessor :generator

      # Turns this process into a map generator. Call it from test_helper.rb when
      # CRYSTALBALL_MAP is set; otherwise nothing is installed and the run is a normal
      # Minitest run.
      #
      #   Crystalball::Minitest.start_map_generation(path: ENV["CRYSTALBALL_MAP"]) if ENV["CRYSTALBALL_MAP"]
      #
      # Call it at load time, not from inside a test: it serialises Minitest's executor,
      # which is only safe before Minitest.run starts it. The map is written when the
      # suite finishes, via Minitest.after_run.
      #
      # @param path [String] a file for a single process, or a directory for a sharded
      #   run — each process writes its own file and the predictor merges the directory.
      # @param clean [Boolean] remove a map directory first. Only the process that owns
      #   the whole run should set it.
      def start_map_generation(path:, root_path: Dir.pwd, version: 1, allow_parallel: false, clean: false)
        # CI commonly sets the variable to an EMPTY string rather than unsetting it
        # (`CRYSTALBALL_MAP: ${{ … && 'tmp/crystalball/' || '' }}`), and in Ruby an empty
        # string is truthy. Without this guard the caller gets
        # "Errno::ENOENT @ rb_sysopen - " with no path in it.
        raise ArgumentError, "path is required: a map file, or a directory ending in /" if path.to_s.empty?

        Executor.serialize! unless allow_parallel

        storage = ::Crystalball::MapStorage::YAMLStorage.new(Pathname(map_file_for(path, clean: clean)))
        generator = MapGenerator.new(storage: storage, root_path: root_path, version: version)
        self.generator = generator
        generator.start!(allow_parallel: allow_parallel)
        Hooks.install!
        # Capture the object rather than reading the accessor when the hook fires:
        # stop_map_generation nils the accessor, and a nil here would blow up at shutdown.
        # finalize! is a no-op on an already-finalised generator, so a stopped run is safe.
        ::Minitest.after_run { generator.finalize! } if defined?(::Minitest)
        generator
      end

      def stop_map_generation
        generator&.finalize!
        self.generator = nil
      end

      # A directory path means "this run may be sharded": every process gets its own
      # map file, and Crystalball::MapStorage::YAMLStorage.load merges a directory.
      #
      # The name carries the HOSTNAME as well as the pid. Pids collide: four shards in
      # four containers routinely produce the same pid, and a merge that flattens those
      # files into one directory then silently loses a quarter of the map — the map
      # still loads, still passes its metadata guard, and under-selects without a trace.
      def map_file_for(path, clean: false)
        return path unless File.directory?(path) || path.end_with?("/")

        FileUtils.rm_rf(path) if clean
        FileUtils.mkdir_p(path)
        File.join(path, "map-#{Socket.gethostname}-#{Process.pid}.yml")
      end
    end
  end
end
