# frozen_string_literal: true

require "rspec/core"
require_relative "test_recorder"

module Moviola
  # Records every RSpec example and saves the failed ones as HTML viewers in
  # tmp/moviola/ (see Moviola::TestRecorder). Require it from spec_helper.rb
  # or with `rspec -r moviola/rspec`.
  module RSpec
    # The exception an example failed with, nil if it passed. An example
    # marked pending is expected to fail, so it does not count.
    def self.failure(example)
      example.exception unless example.pending?
    end
  end
end

RSpec.configure do |config|
  config.around(:example) do |example|
    Moviola.tests.record(example.full_description) do
      example.run
      Moviola::RSpec.failure(example)
    end
  end

  config.after(:suite) do
    summary = Moviola.tests.summary
    $stdout.puts(summary) if summary
  end
end
