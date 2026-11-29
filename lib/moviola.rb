# frozen_string_literal: true

require_relative "moviola/version"
require_relative "moviola/inspector"
require_relative "moviola/path_filter"

# moviola records the execution of Ruby code, line by line, so it can be
# replayed back and forth after the fact.
module Moviola
  class Error < StandardError; end
end
