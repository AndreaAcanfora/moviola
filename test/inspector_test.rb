# frozen_string_literal: true

require "test_helper"

class InspectorTest < Minitest::Test
  def inspector(limit = 20)
    Moviola::Inspector.new(limit: limit)
  end

  def test_inspects_values
    assert_equal "[1, \"a\", :b]", inspector.call([1, "a", :b])
  end

  def test_truncates_long_values_to_the_limit
    out = inspector.call("x" * 100)
    assert_equal 20, out.length
    assert out.end_with?("…")
  end

  def test_survives_a_raising_inspect
    broken = Class.new { def inspect = raise(NotImplementedError, "nope") }.new
    assert_match(/\A#<#<Class:.*> \(#inspect raised NotImplementedError\)>\z/, inspector(200).call(broken))
  end

  def test_survives_basic_object
    assert_equal "#<BasicObject (#inspect raised NoMethodError)>", inspector(200).call(BasicObject.new)
  end

  def test_survives_inspect_returning_a_non_string
    odd = Class.new { def inspect = 42 }.new
    assert_match(/#inspect returned Integer/, inspector(200).call(odd))
  end

  def test_always_returns_valid_utf8
    out = inspector(200).text("caf\xE9".b)
    assert_equal Encoding::UTF_8, out.encoding
    assert_predicate out, :valid_encoding?
  end

  def test_rejects_a_non_positive_limit
    assert_raises(ArgumentError) { Moviola::Inspector.new(limit: 0) }
  end
end
