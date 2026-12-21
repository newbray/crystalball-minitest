# frozen_string_literal: true

require "test_helper"

class MapGeneratorTest < Minitest::Test
  include RepoHelpers

  GREETER = <<~RUBY
    class Greeter
      def greet
        "hello"
      end
    end
  RUBY

  class FakeParallelExecutor
    def size
      4
    end
  end

  def setup
    @dir = File.realpath(Dir.mktmpdir("crystalball-minitest-generator"))
    write_file(@dir, "lib/greeter.rb", GREETER)
    @map_path = File.join(@dir, "tmp", "map.yml")
    @generator = build_generator
  end

  def teardown
    FileUtils.remove_entry(@dir) if @dir && Dir.exist?(@dir)
    FileUtils.remove_entry(@outside) if @outside && Dir.exist?(@outside)
  end

  def test_records_the_files_a_test_executed
    @generator.start!
    @generator.record(uid: uid, file_path: "test/greeter_test.rb") { load_greeter }

    assert_includes @generator.map[uid], "lib/greeter.rb"
  end

  def test_a_test_that_touches_nothing_records_no_files
    @generator.start!
    load_greeter # already loaded, so no coverage delta below
    @generator.record(uid: uid, file_path: "test/greeter_test.rb") { :untouched }

    assert_empty @generator.map[uid]
  end

  # The baseline is built from the table captured BEFORE each test, so a file that is
  # first loaded outside a test is not attributed to the next one, and a file first
  # loaded INSIDE a test is attributed to that test.
  def test_a_file_first_loaded_inside_a_test_belongs_to_that_test
    write_file(@dir, "lib/farewell.rb", "class Farewell; def bye; 'bye'; end; end\n")
    @generator.start!
    load File.join(@dir, "lib", "farewell.rb")

    outside = "#{uid}:outside"
    @generator.record(uid: outside, file_path: "test/greeter_test.rb") { :untouched }
    assert_empty @generator.map[outside], "a file loaded before the test is not its coverage"

    inside = "#{uid}:inside"
    @generator.record(uid: inside, file_path: "test/greeter_test.rb") do
      load File.join(@dir, "lib", "farewell.rb")
    end
    assert_includes @generator.map[inside], "lib/farewell.rb"
  end

  def test_the_block_value_is_returned_so_run_stays_transparent
    @generator.start!

    assert_equal :from_the_test, @generator.record(uid: uid, file_path: "test/greeter_test.rb") { :from_the_test }
  end

  # The delta is per test: coverage spent in an earlier test must not be attributed to a
  # later one, and a file executed again IS recorded again. This is the semantics the
  # single post-test Coverage.result(clear: true) call has to preserve.
  def test_each_test_gets_its_own_delta_and_a_repeat_execution_is_still_recorded
    @generator.start!
    @generator.record(uid: uid, file_path: "test/greeter_test.rb") { load_greeter }

    idempotent = "#{uid}:2"
    @generator.record(uid: idempotent, file_path: "test/greeter_test.rb") { :untouched }
    assert_empty @generator.map[idempotent], "a test that touches nothing inherits no coverage"

    again = "#{uid}:3"
    @generator.record(uid: again, file_path: "test/greeter_test.rb") { load_greeter }
    assert_includes @generator.map[again], "lib/greeter.rb"
  end

  def test_finalize_writes_a_map_crystalball_can_load
    @generator.start!
    @generator.record(uid: uid, file_path: "test/greeter_test.rb") { load_greeter }

    assert @generator.finalize!

    map = Crystalball::MapStorage::YAMLStorage.load(Pathname(@map_path))
    assert_includes map.example_groups.keys, uid
    assert_includes map.example_groups[uid], "lib/greeter.rb"
    assert_equal "Crystalball::ExecutionMap", map.metadata.to_h[:type]
  end

  def test_finalize_writes_nothing_when_no_test_was_recorded
    @generator.start!

    refute @generator.finalize!
  end

  def test_recording_before_start_raises
    assert_raises(Crystalball::Minitest::MapGenerator::NotStartedError) do
      @generator.record(uid: uid, file_path: "test/greeter_test.rb") { :nope }
    end
  end

  def test_paths_outside_the_repository_are_ignored
    @outside = File.realpath(Dir.mktmpdir("crystalball-minitest-outside"))
    outside_file = File.join(@outside, "elsewhere.rb")
    File.write(outside_file, "class Elsewhere\n  def call\n    :ok\n  end\nend\n")

    @generator.start!
    @generator.record(uid: uid, file_path: "test/greeter_test.rb") { load outside_file }

    assert_empty @generator.map[uid]
  end

  def test_start_refuses_a_parallel_executor
    original = Minitest.parallel_executor
    Minitest.parallel_executor = FakeParallelExecutor.new

    error = assert_raises(Crystalball::Minitest::ParallelRunError) { @generator.start! }
    assert_match(/Coverage is process-wide/, error.message)
  ensure
    Minitest.parallel_executor = original
  end

  def test_start_can_be_told_to_allow_a_parallel_executor
    original = Minitest.parallel_executor
    Minitest.parallel_executor = FakeParallelExecutor.new

    assert @generator.start!(allow_parallel: true)
  ensure
    Minitest.parallel_executor = original
  end

  private

  def build_generator
    Crystalball::Minitest::MapGenerator.new(
      storage: Crystalball::MapStorage::YAMLStorage.new(Pathname(@map_path)),
      root_path: @dir
    )
  end

  def uid
    "test/greeter_test.rb[GreeterTest#test_greet]"
  end

  def load_greeter
    load File.join(@dir, "lib/greeter.rb")
    Greeter.new.greet
  end
end
