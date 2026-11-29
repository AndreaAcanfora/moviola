# frozen_string_literal: true

require "test_helper"

class MoviolaTest < Minitest::Test
  def test_has_a_version
    assert_match(/\A\d+\.\d+\.\d+\z/, Moviola::VERSION)
  end
end
