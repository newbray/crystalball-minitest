# frozen_string_literal: true

require "json"
require "optparse"

require "crystalball/minitest/predictor"

module Crystalball
  module Minitest
    # Prints the test files a change affects, for a CI step to feed to the test runner.
    #
    #   crystalball-minitest-predict --map tmp/crystalball
    #
    # In `paths` format it prints one test file per line, or the single word FULL when
    # the change touches something that must run the whole suite.
    class CLI
      def self.run(argv, out: $stdout, err: $stderr)
        new(argv, out: out, err: err).run
      end

      def initialize(argv, out: $stdout, err: $stderr)
        @argv = argv.dup
        @out = out
        @err = err
        @options = {
          map: "tmp/crystalball",
          workdir: ".",
          format: "paths",
          full_run_paths: []
        }
      end

      def run
        return 0 unless parse!

        result = ::Crystalball::Minitest::Predictor.new(**predictor_options).call
        emit(result)
        0
      rescue OptionParser::ParseError => e
        @err.puts "crystalball-minitest-predict: #{e.message}"
        2
      rescue StandardError => e
        @err.puts "crystalball-minitest-predict: #{e.class}: #{e.message}"
        1
      end

      private

      def parse!
        parser = OptionParser.new do |opts|
          opts.banner = "Usage: crystalball-minitest-predict --map PATH [options]"
          opts.on("--map PATH", "Map file, or a directory of map files") { |v| @options[:map] = v }
          opts.on("--from REV", "Diff base (default: the commit the map was built at)") { |v| @options[:from] = v }
          opts.on("--to REV", "Diff head (default: the working tree)") { |v| @options[:to] = v }
          opts.on("--workdir DIR", "Repository root (default: .)") { |v| @options[:workdir] = v }
          opts.on("--full-if REGEXP", "Regexp of changed paths that force a full run (repeatable)") do |v|
            @options[:full_run_paths] << Regexp.new(v)
          end
          opts.on("--format FORMAT", %w[paths json], "paths (default) or json") { |v| @options[:format] = v }
          opts.on("-h", "--help", "Show this message") do
            @out.puts opts
            return false
          end
        end
        parser.parse!(@argv)
        true
      end

      def predictor_options
        options = {
          map_path: @options[:map],
          workdir: @options[:workdir],
          from: @options[:from],
          to: @options[:to]
        }
        options[:full_run_paths] = @options[:full_run_paths] unless @options[:full_run_paths].empty?
        options
      end

      def emit(result)
        if @options[:format] == "json"
          @out.puts JSON.generate(
            full_run: result.full_run?, files: result.files, changed_files: result.changed_files
          )
        elsif result.full_run?
          @out.puts "FULL"
        else
          result.files.each { |file| @out.puts file }
        end
      end
    end
  end
end
