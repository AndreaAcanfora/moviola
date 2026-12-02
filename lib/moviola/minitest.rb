# frozen_string_literal: true

require "minitest"
require_relative "test_recorder"

module Moviola
  # Records every Minitest test and saves the failed ones as HTML viewers
  # in tmp/moviola/ (see Moviola::TestRecorder). Require it from the test
  # helper, after minitest:
  #
  #   require "minitest/autorun"
  #   require "moviola/minitest"
  module Minitest
    # Prepended to Minitest::Test: #run is where Minitest calls setup, the
    # test and teardown, and catches what they raise.
    module Recording
      def run
        result = nil
        Moviola.tests.record("#{self.class.name}##{name}") do
          result = super
          Moviola::Minitest.failure(result)
        end
        result
      end
    end

    # The exception a test failed with: the original one for an error, the
    # assertion for a failed assertion, nil for a test that passed or was
    # skipped.
    def self.failure(result)
      return if result.passed? || result.skipped?

      failure = result.failure
      failure.respond_to?(:error) ? failure.error : failure
    end
  end
end

Minitest::Test.prepend(Moviola::Minitest::Recording)
Minitest.after_run do
  summary = Moviola.tests.summary
  $stdout.puts(summary) if summary
end
