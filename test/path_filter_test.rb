# frozen_string_literal: true

require "test_helper"

class PathFilterTest < Minitest::Test
  def test_records_files_under_include
    filter = Moviola::PathFilter.new(include: ["/app"])
    assert filter.record?("/app/models/user.rb")
    refute filter.record?("/other/user.rb")
  end

  def test_a_directory_does_not_match_a_longer_sibling
    refute Moviola::PathFilter.new(include: ["/app"]).record?("/application/user.rb")
  end

  def test_exclude_beats_include
    filter = Moviola::PathFilter.new(include: ["/app"], exclude: ["/app/vendor"])
    refute filter.record?("/app/vendor/lib.rb")
    assert filter.record?("/app/lib.rb")
  end

  def test_skips_internal_eval_and_command_line_code
    filter = Moviola::PathFilter.new(include: ["/"])
    refute filter.record?("<internal:kernel>")
    refute filter.record?("(eval)")
    refute filter.record?("(eval at /app/x.rb:3)")
    refute filter.record?("-e")
    refute filter.record?(nil)
  end

  def test_skips_moviola_and_the_standard_library_even_when_included
    filter = Moviola::PathFilter.new(include: ["/"])
    refute filter.record?(File.join(Moviola::PathFilter::OWN_DIR, "moviola/recorder.rb"))
    refute filter.record?(File.join(Moviola::PathFilter::OWN_EXE, "moviola"))
    refute filter.record?(File.join(RbConfig::CONFIG["rubylibdir"], "set.rb"))
  end

  def test_relative_paths_are_resolved_against_the_working_directory
    assert Moviola::PathFilter.new(include: [Dir.pwd]).record?("app/x.rb")
  end
end
