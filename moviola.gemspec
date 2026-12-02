# frozen_string_literal: true

require_relative "lib/moviola/version"

Gem::Specification.new do |spec|
  spec.name = "moviola"
  spec.version = Moviola::VERSION
  spec.authors = ["Andrea Acanfora"]
  spec.summary = "Record a Ruby program line by line and scrub through it in one HTML file."
  spec.description = <<~DESC
    moviola records every line a Ruby program (or a failing test) runs, with local
    variables, calls, return values and exceptions, and saves it as a single
    self-contained HTML file you can scrub back and forth in any browser.
  DESC
  spec.homepage = "https://github.com/AndreaAcanfora/moviola"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 3.2"

  spec.metadata["source_code_uri"] = spec.homepage
  spec.metadata["rubygems_mfa_required"] = "true"

  spec.files = Dir["lib/**/*", "exe/*", "README.md", "CHANGELOG.md", "LICENSE"]
  spec.bindir = "exe"
  spec.executables = ["moviola"]
  spec.require_paths = ["lib"]
end
