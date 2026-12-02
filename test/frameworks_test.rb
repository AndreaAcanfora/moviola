# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "open3"
require "rbconfig"

# Runs real Minitest and RSpec suites, with moviola/minitest and
# moviola/rspec loaded, in a separate process and a project of their own.
class FrameworksTest < Minitest::Test
  LIB = File.expand_path("../lib", __dir__)

  CART = <<~RUBY
    class Cart
      def initialize(items)
        @items = items
      end

      def total
        @items.sum { |item| item[:price] * item[:quantity] }
      end
    end
  RUBY

  MINITEST = <<~RUBY
    require "minitest/autorun"
    require "moviola/minitest"
    require_relative "cart"

    class CartTest < Minitest::Test
      def test_passes
        assert_equal 6, Cart.new([{ price: 2, quantity: 3 }]).total
      end

      def test_fails
        cart = Cart.new([{ price: 2, quantity: 3 }, { price: 1, quantity: 1 }])
        assert_equal 6, cart.total
      end

      def test_errors
        Cart.new([{ price: 2 }]).total
      end

      def test_skips
        skip "later"
      end
    end
  RUBY

  SPEC = <<~RUBY
    require "moviola/rspec"
    require_relative "cart"

    RSpec.describe Cart do
      it "passes" do
        expect(Cart.new([{ price: 2, quantity: 3 }]).total).to eq(6)
      end

      it "fails" do
        cart = Cart.new([{ price: 2, quantity: 3 }, { price: 1, quantity: 1 }])
        expect(cart.total).to eq(6)
      end

      it "errors" do
        Cart.new([{ price: 2 }]).total
      end

      it "is pending" do
        pending "not done"
        expect(1).to eq(2)
      end

      it "is skipped" do
        skip "later"
      end
    end
  RUBY

  def setup
    @dir = Dir.mktmpdir
    File.write(File.join(@dir, "cart.rb"), CART)
  end

  def teardown
    FileUtils.remove_entry(@dir)
  end

  def run_ruby(*args, env: {})
    out, err, status = Open3.capture3(env, RbConfig.ruby, "-I", LIB, *args, chdir: @dir)
    [status.exitstatus, out, err]
  end

  def saved
    Dir.glob("tmp/moviola/*.html", base: @dir).sort
  end

  def recording(name)
    recording_in_page(File.read(File.join(@dir, "tmp/moviola", name)))
  end

  def test_minitest_saves_the_failed_tests
    File.write(File.join(@dir, "cart_test.rb"), MINITEST)
    status, out, err = run_ruby("cart_test.rb")

    assert_equal 1, status, err
    assert_match "4 runs, 2 assertions, 1 failures, 1 errors, 1 skips", out
    assert_match "moviola: recorded 2 failed tests in tmp/moviola/", out
    assert_equal %w[tmp/moviola/CartTest_test_errors.html tmp/moviola/CartTest_test_fails.html], saved

    failed = recording("CartTest_test_fails.html")
    assert_equal "Minitest::Assertion", failed["error"]["class"]
    assert_equal ["cart.rb", "cart_test.rb"], failed["files"].map { |file| file["path"] }.sort
    assert_includes failed["frames"].map { |frame| frame["label"] }, "CartTest#test_fails"
    assert(failed["events"].any? { |event| event.dig("locals", "cart").to_s.start_with?("#<Cart") })

    errored = recording("CartTest_test_errors.html")
    assert_equal "TypeError", errored["error"]["class"]
    assert_match(/\Acart\.rb:7:/, errored["error"]["backtrace"].first)
  end

  def test_minitest_records_nothing_with_moviola_0
    File.write(File.join(@dir, "cart_test.rb"), MINITEST)
    status, out, = run_ruby("cart_test.rb", env: { "MOVIOLA" => "0" })

    assert_equal 1, status
    refute_match "moviola:", out
    assert_empty saved
  end

  def test_rspec_saves_the_failed_examples
    skip "rspec-core is not installed" unless rspec?
    File.write(File.join(@dir, "cart_spec.rb"), SPEC)
    status, out, err = run_ruby("-e", 'require "rspec/core"; exit RSpec::Core::Runner.run(ARGV)', "cart_spec.rb")

    assert_equal 1, status, err
    assert_match "5 examples, 2 failures, 2 pending", out
    assert_match "moviola: recorded 2 failed tests in tmp/moviola/", out
    assert_equal %w[tmp/moviola/Cart_errors.html tmp/moviola/Cart_fails.html], saved

    failed = recording("Cart_fails.html")
    assert_equal "RSpec::Expectations::ExpectationNotMetError", failed["error"]["class"]
    assert_includes failed["frames"].map { |frame| frame["label"] }, "Cart#total"
    assert_equal "TypeError", recording("Cart_errors.html")["error"]["class"]
  end

  def rspec?
    Gem::Specification.find_by_name("rspec-core")
  rescue Gem::MissingSpecError
    false
  end
end
