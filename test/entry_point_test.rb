# frozen_string_literal: true

require "test_helper"

# The public entry point and the sharded (directory) form. Nothing else in this suite
# exercises them, and they are what a consumer actually calls.
class EntryPointTest < Minitest::Test
  include RepoHelpers

  def setup
    @dir = File.realpath(Dir.mktmpdir("crystalball-minitest-entry"))
    @map_dir = File.join(@dir, "maps")
  end

  def teardown
    # Stop what this test started, so the Minitest.after_run hook it installed has nothing
    # left to write into a directory teardown removes. finalize! on a stopped generator is
    # a no-op, which is what makes that safe.
    Crystalball::Minitest.stop_map_generation
    Crystalball::Minitest.generator = nil
    FileUtils.remove_entry(@dir) if @dir && Dir.exist?(@dir)
  end

  def test_a_directory_path_gives_each_process_its_own_map_file
    generator = Crystalball::Minitest.start_map_generation(path: "#{@map_dir}/", root_path: @dir)

    assert generator.started?
    files = Dir.glob(File.join(@map_dir, "*.yml"))
    assert_equal 1, files.size
    assert_match(/-#{Process.pid}\.yml\z/, files.first)
    # The hostname is in the name too: pids collide across containers, and a flattened
    # merge would then lose a shard's map without any error.
    assert_includes File.basename(files.first), Socket.gethostname
  end

  def test_a_file_path_is_used_as_given
    path = File.join(@dir, "map.yml")

    Crystalball::Minitest.start_map_generation(path: path, root_path: @dir)

    assert File.exist?(path)
  end

  def test_clean_removes_maps_left_by_an_earlier_run
    FileUtils.mkdir_p(@map_dir)
    stale = File.join(@map_dir, "map-1.yml")
    File.write(stale, "stale")

    Crystalball::Minitest.start_map_generation(path: "#{@map_dir}/", root_path: @dir, clean: true)

    refute File.exist?(stale), "a map from an earlier commit would break the merge"
  end

  def test_stop_map_generation_finalises_and_clears
    generator = Crystalball::Minitest.start_map_generation(path: "#{@map_dir}/", root_path: @dir)
    generator.record(uid: "test/x_test.rb[X#test_y]", file_path: "test/x_test.rb") { :noop }

    Crystalball::Minitest.stop_map_generation

    assert_nil Crystalball::Minitest.generator
    refute generator.started?
  end

  def test_a_blank_path_raises_a_clear_error
    # CI often sets the variable to "" rather than unsetting it, and "" is truthy.
    error = assert_raises(ArgumentError) do
      Crystalball::Minitest.start_map_generation(path: "", root_path: @dir)
    end

    assert_match(/path is required/, error.message)
  end

  def test_maps_from_separate_processes_merge_into_one
    commit = "0" * 40
    write_process_map(File.join(@map_dir, "map-1.yml"), commit, "test/a_test.rb[A#test_x]" => ["app/a.rb"])
    write_process_map(File.join(@map_dir, "map-2.yml"), commit, "test/b_test.rb[B#test_y]" => ["app/b.rb"])

    map = Crystalball::MapStorage::YAMLStorage.load(Pathname(@map_dir))

    assert_equal ["test/a_test.rb[A#test_x]", "test/b_test.rb[B#test_y]"], map.example_groups.keys.sort
  end

  private

  def write_process_map(path, commit, example_groups)
    FileUtils.mkdir_p(File.dirname(path))
    storage = Crystalball::MapStorage::YAMLStorage.new(Pathname(path))
    storage.dump(type: "Crystalball::ExecutionMap", commit: commit, timestamp: 0, version: 1)
    storage.dump(example_groups)
  end
end
