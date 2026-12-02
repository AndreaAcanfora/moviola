# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "open3"
require "rbconfig"
require "moviola/cli"

class CLITest < Minitest::Test
  EXE = File.expand_path("../exe/moviola", __dir__)

  SHOP = <<~RUBY
    PRICES = { "apple" => 3, "pear" => 5 }.freeze

    def total(items)
      items.sum { |item| PRICES.fetch(item) }
    end

    puts total(ARGV) if __FILE__ == $0
  RUBY

  def setup
    @dir = Dir.mktmpdir
    File.write(File.join(@dir, "shop.rb"), SHOP)
  end

  def teardown
    FileUtils.remove_entry(@dir)
  end

  # Runs the command in the temporary directory: [status, stdout, stderr].
  def moviola(*argv)
    out = StringIO.new
    err = StringIO.new
    status = nil
    Dir.chdir(@dir) do
      script_out, = capture_io { status = Moviola::CLI.new(out: out, err: err).run(argv) }
      out.write(script_out)
    end
    [status, out.string, err.string]
  end

  def recording(path)
    JSON.parse(File.read(File.join(@dir, path)))
  end

  def test_runs_a_script_with_its_arguments_and_writes_the_viewer
    status, out, err = moviola("run", "shop.rb", "apple", "pear")

    assert_equal 0, status
    assert_equal "8\n", out
    assert_match %r{recorded \d+ steps → tmp/moviola/shop\.html}, err
    html = File.read(File.join(@dir, "tmp/moviola/shop.html"))
    assert_includes html, "<title>shop.rb — moviola</title>"
  end

  def test_the_run_word_is_optional_and_json_is_chosen_by_extension
    status, = moviola("-o", "out/shop.json", "shop.rb", "apple")

    assert_equal 0, status
    data = recording("out/shop.json")
    assert_equal "moviola/1", data["format"]
    assert_equal ["shop.rb"], data["files"].map { |f| f["path"] }
    assert(data["events"].any? { |e| e["type"] == "return" && e["value"] == "3" })
    assert_nil data["result"], "load's true is not the script's result"
  end

  def test_a_script_that_raises_exits_with_1_and_reports_the_error
    status, _, err = moviola("-o", "shop.json", "shop.rb", "kiwi")

    assert_equal 1, status
    assert_includes err, "the program raised KeyError: key not found: \"kiwi\""
    assert_match(/^    shop\.rb:4:in /, err)
    assert_equal "KeyError", recording("shop.json")["error"]["class"]
  end

  def test_options_can_follow_the_run_word
    status, = moviola("run", "-q", "-o", "out/shop.json", "shop.rb", "pear")

    assert_equal 0, status
    assert(recording("out/shop.json")["events"].any? { |e| e["type"] == "return" && e["value"] == "5" })
  end

  def test_the_demo_example_fails_on_the_tax_lookup
    out = File.join(@dir, "demo.json")
    status = nil
    Dir.chdir(File.expand_path("..", __dir__)) do
      capture_io { status = Moviola::CLI.new(out: StringIO.new, err: StringIO.new).run(["-o", out, "examples/checkout.rb"]) }
    end

    assert_equal 1, status
    data = JSON.parse(File.read(out))
    assert_equal ["KeyError", 'key not found: "UK"'], data["error"].values_at("class", "message")
    assert_equal ["examples/checkout.rb"], data["files"].map { |f| f["path"] }
  end

  def test_records_code_given_with_e
    status, out, = moviola("-o", "e.json", "-e", "words = ARGV.map(&:upcase)\nputs words.join(' ')", "a", "b")

    assert_equal 0, status
    assert_equal "A B\n", out
    data = recording("e.json")
    assert_equal [{ "path" => "-e", "source" => "words = ARGV.map(&:upcase)\nputs words.join(' ')" }], data["files"]
    assert_equal "[\"A\", \"B\"]", data["events"].last["locals"]["words"]
  end

  def test_exit_ends_the_recording_with_its_status
    status, = moviola("-o", "exit.json", "-e", "x = 1\nexit 3\nx = 2")

    assert_equal 3, status
    data = recording("exit.json")
    assert_nil data["error"]
    assert_equal [1, 2], data["events"].select { |e| e["type"] == "line" }.map { |e| e["line"] }
  end

  def test_options_reach_the_recorder
    File.write(File.join(@dir, "loop.rb"), "10.times { |i| i * 2 }\n")
    _, _, err = moviola("-q", "--max-events", "5", "--max-inspect", "3", "-o", "loop.json", "loop.rb")

    assert_empty err
    data = recording("loop.json")
    assert data["truncated"]
    assert_equal 5, data["events"].size
  end

  def test_exclude_and_include_choose_the_files
    FileUtils.mkdir_p(File.join(@dir, "lib"))
    File.write(File.join(@dir, "lib/helper.rb"), "def helper = 42\n")
    File.write(File.join(@dir, "main.rb"), "require_relative 'lib/helper'\nhelper\n")

    moviola("--exclude", "lib", "-o", "a.json", "main.rb")
    assert_equal ["main.rb"], recording("a.json")["files"].map { |f| f["path"] }

    moviola("--include", "lib", "-o", "b.json", "main.rb")
    assert_equal ["lib/helper.rb"], recording("b.json")["files"].map { |f| f["path"] }
  end

  def test_restores_argv_and_program_name
    argv = ARGV.dup
    name = $PROGRAM_NAME
    moviola("-q", "-e", "$0 = 'x'; ARGV << 'y'")

    assert_equal argv, ARGV
    assert_equal name, $PROGRAM_NAME
  end

  def test_usage_errors_exit_with_2
    assert_equal 2, moviola[0]
    assert_equal 2, moviola("missing.rb")[0]
    status, _, err = moviola("--max-events", "0", "shop.rb")
    assert_equal 2, status
    assert_includes err, "must be positive"
    assert_equal 2, moviola("--nope")[0]
  end

  def test_help_and_version
    assert_equal [0, "moviola #{Moviola::VERSION}\n", ""], moviola("--version")
    status, out, = moviola("--help")
    assert_equal 0, status
    assert_includes out, "Usage: moviola"
  end

  def test_the_executable_runs_from_a_shell
    out, err, status = Open3.capture3(RbConfig.ruby, EXE, "-o", "shop.json", "shop.rb", "pear", chdir: @dir)

    assert_equal 0, status.exitstatus, err
    assert_equal "5\n", out
    assert File.file?(File.join(@dir, "shop.json"))
  end
end
