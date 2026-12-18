# frozen_string_literal: true

require "open3"
require "pathname"

require "crystalball/minitest/requires"

module Crystalball
  module Minitest
    # Turns a Crystalball map plus a git diff into the list of test files to run.
    #
    # The map, its storage and the coverage detector all come from Crystalball. The
    # diff and the selection do not: Crystalball::Predictor goes through
    # Crystalball::GitRepo, which calls `Git.open(...).lib` and patches `Git::Base` —
    # API that the git gem changed in 6.x (Git.open now returns a Git::Repository), so
    # on a current Ruby the published predictor raises before it predicts anything.
    # The selection itself is small, so it lives here, against the git CLI.
    class Predictor
      # Paths whose change can affect every test without appearing in any coverage
      # delta — eager-loaded config, schema, the test helper itself. A change here
      # must run the whole suite, or a real failure is skipped silently.
      DEFAULT_FULL_RUN_PATHS = [
        %r{\Aconfig/},
        %r{\Adb/(schema\.rb|migrate/)},
        %r{\AGemfile(\.lock)?\z},
        %r{\Atest/test_helper\.rb\z},
        %r{\A\.github/},
        %r{\A\.rubocop}
      ].freeze

      # Paths that are themselves tests. A changed test file always runs: one the map has
      # never seen cannot be selected by coverage, because it did not exist when the map
      # was built — and that is precisely the file a PR has just written, which is the one
      # most likely to be the point of the PR.
      #
      # Anchored to test/ on purpose. An unanchored "_test.rb anywhere" rule also matched
      # the test files shipped INSIDE vendored gems (vendor/bundle/.../rack-rewrite-1.5.1/
      # test/rack-rewrite_test.rb), which are not this suite's tests and cannot be run by
      # it — `rails test` died with "uninitialized constant Test". Override with
      # test_file_paths: if your suite lives somewhere else.
      DEFAULT_TEST_FILE_PATHS = [%r{\Atest/.*_test\.rb\z}].freeze

      # Untracked files count as changes — under-selecting is the dangerous direction —
      # but build artefacts must not. A CI workspace using bundler-cache installs the whole
      # bundle into vendor/bundle, which is neither tracked nor ignored, so every gem file
      # in it reads as a change; and because Coverage attributes vendored gem files too,
      # those "changes" then match thousands of map entries. One PR went from 1 predicted
      # file to 803 that way. Override with untracked_exclusions:.
      DEFAULT_UNTRACKED_EXCLUSIONS = [
        %r{\A(vendor|node_modules|tmp|log|coverage|pkg|\.bundle|\.git)/}
      ].freeze

      Result = Struct.new(:files, :full_run, :changed_files, keyword_init: true) do
        def full_run?
          full_run
        end
      end

      attr_reader :map_path, :workdir, :from, :to, :full_run_paths, :test_file_paths,
                  :untracked_exclusions, :associated

      # @param map_path [String] map file, or a directory of map files
      # @param workdir [String] repository root
      # @param from [String, nil] diff base; defaults to the commit the map was built at
      # @param to [String, nil] diff head; nil means the working tree
      # @param full_run_paths [Array<Regexp>] changes that force the whole suite
      # @param associated [Array<Array(Regexp, String)>] convention fallbacks as
      #   [from_regexp, to_format] pairs, e.g. [%r{app/(.*)/(.*)\.rb}, "test/%s/%s_test.rb"]
      # @param test_file_paths [Array<Regexp>] changed paths that are themselves tests and
      #   therefore always run, mapped or not
      def initialize(map_path:, workdir: ".", from: nil, to: nil,
                     full_run_paths: DEFAULT_FULL_RUN_PATHS,
                     test_file_paths: DEFAULT_TEST_FILE_PATHS,
                     untracked_exclusions: DEFAULT_UNTRACKED_EXCLUSIONS, associated: [])
        @map_path = map_path
        @workdir = workdir
        @from = from
        @to = to
        @full_run_paths = full_run_paths
        @test_file_paths = test_file_paths
        @untracked_exclusions = untracked_exclusions
        @associated = associated
      end

      def call
        map = load_map

        # An empty map predicts nothing for every change, which reads as "all clear".
        return full_run_result([]) if map.example_groups.nil? || map.example_groups.empty?

        changed_files = changed_files(map)
        return full_run_result(changed_files) if changed_files.any? { |path| full_run?(path) }

        Result.new(files: test_files(map, changed_files), full_run: false, changed_files: changed_files)
      end

      private

      def load_map
        ::Crystalball::MapStorage::YAMLStorage.load(Pathname(map_path))
      rescue ArgumentError => e
        # crystalball 0.7.0 as published calls YAML.safe_load(yaml, [Symbol]); Psych 4
        # made those keyword arguments. Point at the fix rather than at a stack trace.
        raise ArgumentError, "#{e.message} — this Crystalball predates Psych 4; use a build with " \
                             "the Psych fix (newbray/crystalball) on Ruby 3.1+."
      end

      # Changes since the merge base, matching Crystalball's own three-dot semantics.
      # Untracked files are included: under-selecting is the dangerous direction.
      def changed_files(map)
        base = from || map.commit
        raise ArgumentError, "no base commit: pass --from, or generate the map inside a git repository" if base.to_s.empty?

        ancestor = to ? git("merge-base", base, to) : git("merge-base", base, "HEAD")
        changed = to ? git_lines("diff", "--name-only", ancestor, to) : git_lines("diff", "--name-only", ancestor)
        untracked = git_lines("ls-files", "--others", "--exclude-standard")
                    .reject { |path| untracked_exclusions.any? { |pattern| pattern.match?(path) } }
        (changed + untracked).uniq.sort.reject { |path| map_artifact?(path) }
      end

      # The map is written into the working tree, so it shows up as an untracked change.
      # It describes the suite; it cannot affect it.
      def map_artifact?(path)
        candidate = File.expand_path(path, workdir)
        target = File.expand_path(map_path, workdir)
        return candidate.start_with?("#{target}/") if File.directory?(target)

        candidate == target
      end

      def test_files(map, changed_files)
        files = map.example_groups.select { |_uid, used| changed_files.any? { |file| used.include?(file) } }
                                  .keys.map { |uid| uid.split("[").first }

        # Coverage cannot select a test file the map never saw — it did not exist when the
        # map was built — so a PR that adds a test would otherwise never run it, and
        # nothing would turn red. Changed test files always run.
        files.concat(changed_files.select { |path| test_file_paths.any? { |pattern| pattern.match?(path) } })

        associated.each do |from_pattern, to_format|
          changed_files.grep(from_pattern).each do |path|
            match = path.match(from_pattern)
            captures = match.names.empty? ? match.captures : match.names.map(&:to_sym).zip(match.captures).to_h
            files << (to_format % captures)
          end
        end

        files.uniq.map { |file| file.sub(%r{\A\./}, "") }
            .select { |file| File.exist?(File.join(workdir, file)) }.sort
      end

      def full_run?(path)
        full_run_paths.any? { |pattern| pattern.match?(path) }
      end

      def full_run_result(changed_files)
        Result.new(files: [], full_run: true, changed_files: changed_files)
      end

      def git(*args)
        out, status = Open3.capture2("git", "-C", workdir, *args, err: File::NULL)
        raise ArgumentError, "#{workdir} is not a git repository" unless status.success?

        out.strip
      end

      def git_lines(*args)
        git(*args).split("\n").reject(&:empty?)
      end
    end
  end
end
