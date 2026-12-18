# frozen_string_literal: true

require "stringio"
require "test_helper"

class CliTest < Minitest::Test
  include RepoHelpers

  GREETER = <<~RUBY
    class Greeter
      def greet
        "hello"
      end
    end
  RUBY

  def test_prints_one_test_file_per_line
    with_repo do |dir|
      map_path = prepared_repo(dir)
      write_file(dir, "app/greeter.rb", GREETER.sub('"hello"', '"hello there"'))

      out = StringIO.new
      code = run_cli(["--map", map_path, "--workdir", dir], out: out)

      assert_equal 0, code
      assert_equal ["test/greeter_test.rb"], out.string.split("\n")
    end
  end

  def test_prints_FULL_when_a_full_run_path_changed
    with_repo do |dir|
      map_path = prepared_repo(dir)
      write_file(dir, "config/initializers/thing.rb", "THING = true\n")

      out = StringIO.new
      code = run_cli(["--map", map_path, "--workdir", dir], out: out)

      assert_equal 0, code
      assert_equal ["FULL"], out.string.split("\n")
    end
  end

  def test_json_format_reports_the_full_run_flag
    with_repo do |dir|
      map_path = prepared_repo(dir)
      write_file(dir, "app/greeter.rb", GREETER.sub('"hello"', '"hello there"'))

      out = StringIO.new
      code = run_cli(["--map", map_path, "--workdir", dir, "--format", "json"], out: out)

      assert_equal 0, code
      payload = JSON.parse(out.string)
      assert_equal false, payload["full_run"]
      assert_equal ["test/greeter_test.rb"], payload["files"]
      assert_includes payload["changed_files"], "app/greeter.rb"
    end
  end

  def test_a_missing_map_exits_one_and_says_why
    with_repo do |dir|
      out = StringIO.new
      err = StringIO.new
      code = run_cli(["--map", File.join(dir, "nope.yml"), "--workdir", dir], out: out, err: err)

      assert_equal 1, code
      assert_match(/NoFilesFoundError/, err.string)
    end
  end

  def test_an_unknown_option_exits_two
    out = StringIO.new
    err = StringIO.new

    assert_equal 2, run_cli(["--nonsense"], out: out, err: err)
    assert_match(/invalid option/, err.string)
  end

  def test_help_exits_zero_and_prints_usage
    out = StringIO.new

    assert_equal 0, run_cli(["--help"], out: out)
    assert_match(/Usage: crystalball-minitest-predict/, out.string)
  end

  private

  def run_cli(argv, out: StringIO.new, err: StringIO.new)
    Crystalball::Minitest::CLI.run(argv, out: out, err: err)
  end

  def prepared_repo(dir)
    write_file(dir, "app/greeter.rb", GREETER)
    write_file(dir, "test/greeter_test.rb", "# greeter test\n")
    commit_all(dir, "initial")
    write_map(dir, {"test/greeter_test.rb[GreeterTest#test_greet]" => ["app/greeter.rb"]})
  end
end
