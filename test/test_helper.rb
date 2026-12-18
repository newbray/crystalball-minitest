# frozen_string_literal: true

$LOAD_PATH.unshift File.expand_path("../lib", __dir__)

require "English"
require "fileutils"
require "pathname"
require "tmpdir"

require "minitest/autorun"
require "crystalball/minitest"
require "crystalball/minitest/cli"

# Coverage attribution is only correct single-threaded and Minitest 6 runs two workers
# by default, so serialise before the run starts — the same thing
# start_map_generation does for a real suite.
Crystalball::Minitest::Executor.serialize!

module RepoHelpers
  # A throwaway git repository, with a deterministic identity so commits work on a
  # machine that has no global git config.
  def with_repo
    dir = File.realpath(Dir.mktmpdir("crystalball-minitest"))
    git(dir, "init", "-q")
    git(dir, "config", "user.email", "test@example.com")
    git(dir, "config", "user.name", "Crystalball Minitest")
    yield dir
  ensure
    FileUtils.remove_entry(dir) if dir && Dir.exist?(dir)
  end

  def git(dir, *args)
    output = IO.popen(["git", "-C", dir, *args], err: [:child, :out], &:read)
    raise "git #{args.join(' ')} failed: #{output}" unless $CHILD_STATUS.success?

    output.strip
  end

  def write_file(dir, relative, contents)
    path = File.join(dir, relative)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, contents)
    path
  end

  def commit_all(dir, message)
    git(dir, "add", "-A")
    git(dir, "commit", "-q", "-m", message)
    git(dir, "rev-parse", "HEAD")
  end

  # Writes a map in the format Crystalball::MapStorage::YAMLStorage reads back:
  # a metadata document followed by the example-groups document.
  def write_map(dir, example_groups, commit: nil)
    path = File.join(dir, "tmp", "crystalball_map.yml")
    storage = Crystalball::MapStorage::YAMLStorage.new(Pathname(path))
    storage.dump(
      type: "Crystalball::ExecutionMap",
      commit: commit || git(dir, "rev-parse", "HEAD"),
      timestamp: 0,
      version: 1
    )
    storage.dump(example_groups)
    path
  end
end
