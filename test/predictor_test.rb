# frozen_string_literal: true

require "test_helper"

class PredictorTest < Minitest::Test
  include RepoHelpers

  GREETER = <<~RUBY
    class Greeter
      def greet
        "hello"
      end
    end
  RUBY

  def test_predicts_the_test_file_whose_mapped_source_changed
    with_repo do |dir|
      commit_greeter(dir)
      map_path = write_map(dir, {"test/greeter_test.rb[GreeterTest#test_greet]" => ["app/greeter.rb"]})

      write_file(dir, "app/greeter.rb", GREETER.sub('"hello"', '"hello there"'))

      result = predict(map_path, dir)

      refute result.full_run?
      assert_equal ["test/greeter_test.rb"], result.files
      assert_includes result.changed_files, "app/greeter.rb"
    end
  end

  def test_an_unrelated_change_predicts_nothing
    with_repo do |dir|
      commit_greeter(dir)
      map_path = write_map(dir, {"test/greeter_test.rb[GreeterTest#test_greet]" => ["app/greeter.rb"]})

      write_file(dir, "app/other.rb", "class Other\nend\n")

      result = predict(map_path, dir)

      refute result.full_run?
      assert_empty result.files
    end
  end

  def test_a_change_to_a_full_run_path_forces_the_whole_suite
    with_repo do |dir|
      commit_greeter(dir)
      map_path = write_map(dir, {"test/greeter_test.rb[GreeterTest#test_greet]" => ["app/greeter.rb"]})

      write_file(dir, "config/initializers/thing.rb", "THING = true\n")

      result = predict(map_path, dir)

      assert result.full_run?
      assert_empty result.files
    end
  end

  def test_an_empty_map_forces_the_whole_suite
    with_repo do |dir|
      commit_greeter(dir)
      map_path = write_map(dir, {})

      result = predict(map_path, dir)

      assert result.full_run?, "an empty map would otherwise read as 'nothing to run'"
    end
  end

  def test_convention_fallback_is_unreachable_with_an_empty_map
    with_repo do |dir|
      commit_greeter(dir)
      map_path = write_map(dir, {})

      write_file(dir, "app/greeter.rb", GREETER.sub('"hello"', '"hello there"'))

      result = Crystalball::Minitest::Predictor.new(
        map_path: map_path,
        workdir: dir,
        associated: [[%r{app/(.*)\.rb}, "./test/%s_test.rb"]]
      ).call

      # The forced-full-run guard fires first: with no mapped tests at all, a convention
      # fallback would be the only signal, and "run nothing" is the wrong answer.
      assert result.full_run?
    end
  end

  def test_convention_fallback_adds_files_the_map_missed
    with_repo do |dir|
      commit_greeter(dir)
      write_file(dir, "app/other.rb", "class Other\nend\n")
      write_file(dir, "test/other_test.rb", "# other\n")
      commit_all(dir, "add other")
      map_path = write_map(dir, {"test/greeter_test.rb[GreeterTest#test_greet]" => ["app/greeter.rb"]})

      write_file(dir, "app/other.rb", "class Other\n  def call; end\nend\n")

      result = Crystalball::Minitest::Predictor.new(
        map_path: map_path,
        workdir: dir,
        associated: [[%r{app/(.*)\.rb}, "./test/%s_test.rb"]]
      ).call

      refute result.full_run?
      assert_includes result.files, "test/other_test.rb"
    end
  end

  def test_a_newly_added_test_file_is_always_selected
    with_repo do |dir|
      commit_greeter(dir)
      map_path = write_map(dir, {"test/greeter_test.rb[GreeterTest#test_greet]" => ["app/greeter.rb"]})

      # A file the map has never seen: it did not exist when the map was built, so no
      # coverage entry can point at it. It is still the test this change is about.
      write_file(dir, "test/brand_new_test.rb", "class BrandNewTest\nend\n")

      result = predict(map_path, dir)

      refute result.full_run?
      assert_includes result.files, "test/brand_new_test.rb"
    end
  end

  def test_a_deleted_test_file_is_not_selected
    with_repo do |dir|
      commit_greeter(dir)
      map_path = write_map(dir, {"test/greeter_test.rb[GreeterTest#test_greet]" => ["app/greeter.rb"]})
      write_file(dir, "test/doomed_test.rb", "class DoomedTest\nend\n")
      commit_all(dir, "add doomed")
      File.delete(File.join(dir, "test/doomed_test.rb"))

      result = predict(map_path, dir)

      refute_includes result.files, "test/doomed_test.rb", "a file that no longer exists cannot be run"
    end
  end

  def test_a_test_file_outside_the_suite_is_not_selected
    with_repo do |dir|
      commit_greeter(dir)
      map_path = write_map(dir, {"test/greeter_test.rb[GreeterTest#test_greet]" => ["app/greeter.rb"]})

      # A gem's own test file, exactly as a bundler-cache CI workspace leaves it.
      write_file(dir, "vendor/bundle/gems/thing-1.0.0/test/thing_test.rb", "class ThingTest\nend\n")

      result = predict(map_path, dir)

      refute_includes result.files, "vendor/bundle/gems/thing-1.0.0/test/thing_test.rb",
                      "a vendored gem's test is not this suite's test and cannot be run by it"
      refute_includes result.changed_files, "vendor/bundle/gems/thing-1.0.0/test/thing_test.rb",
                      "a build artefact is not a change"
    end
  end

  def test_an_untracked_source_file_still_counts_as_a_change
    with_repo do |dir|
      commit_greeter(dir)
      map_path = write_map(dir, {"test/greeter_test.rb[GreeterTest#test_greet]" => ["app/greeter.rb"]})

      write_file(dir, "app/brand_new.rb", "class BrandNew\nend\n")

      result = predict(map_path, dir)

      assert_includes result.changed_files, "app/brand_new.rb",
                      "excluding build artefacts must not exclude new source files"
    end
  end

  def test_the_map_file_itself_is_not_treated_as_a_change
    with_repo do |dir|
      commit_greeter(dir)
      map_path = write_map(dir, {"test/greeter_test.rb[GreeterTest#test_greet]" => ["app/greeter.rb"]})

      result = predict(map_path, dir)

      refute_includes result.changed_files, "tmp/crystalball_map.yml"
      assert_empty result.files
    end
  end

  def test_a_workdir_that_is_not_a_repository_raises
    dir = File.realpath(Dir.mktmpdir("crystalball-minitest-norepo"))
    write_file(dir, "test/greeter_test.rb", "# greeter test\n")
    map_path = File.join(dir, "tmp", "map.yml")
    storage = Crystalball::MapStorage::YAMLStorage.new(Pathname(map_path))
    storage.dump(type: "Crystalball::ExecutionMap", commit: "0" * 40, timestamp: 0, version: 1)
    storage.dump("test/greeter_test.rb[GreeterTest#test_greet]" => ["app/greeter.rb"])

    error = assert_raises(ArgumentError) do
      Crystalball::Minitest::Predictor.new(map_path: map_path, workdir: dir).call
    end
    assert_match(/not a git repository/, error.message)
  ensure
    FileUtils.remove_entry(dir) if dir && Dir.exist?(dir)
  end

  private

  def predict(map_path, dir)
    Crystalball::Minitest::Predictor.new(map_path: map_path, workdir: dir).call
  end

  def commit_greeter(dir)
    write_file(dir, "app/greeter.rb", GREETER)
    write_file(dir, "test/greeter_test.rb", "# greeter test\n")
    commit_all(dir, "initial")
  end
end
