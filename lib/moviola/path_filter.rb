# frozen_string_literal: true

require "rbconfig"

module Moviola
  # Decides which source files are worth recording.
  #
  # By default only files under the current directory are recorded: the
  # standard library, installed gems and moviola itself are skipped, because
  # a trace full of library internals hides the code you actually care about.
  class PathFilter
    OWN_DIR = File.expand_path("..", __dir__)
    OWN_EXE = File.expand_path("../../exe", __dir__)

    def initialize(include: [Dir.pwd], exclude: [])
      @include = Array(include).map { |path| directory(path) }
      @exclude = (Array(exclude).map { |path| directory(path) } + default_excludes).uniq
      @cache = {}
    end

    def record?(path)
      return false if path.nil?

      @cache.fetch(path) { @cache[path] = decide(path) }
    end

    private

    # Code with no file behind it ("ruby -e", eval without a file name) is
    # skipped: there would be no source to show.
    def decide(path)
      return false if path == "-e" || path.start_with?("<internal:") || path == "(eval)" ||
                      path.start_with?("(eval at ")

      absolute = File.expand_path(path)
      return false if @exclude.any? { |dir| absolute.start_with?(dir) }

      @include.any? { |dir| absolute.start_with?(dir) }
    end

    def default_excludes
      dirs = [OWN_DIR, OWN_EXE, RbConfig::CONFIG["rubylibdir"], RbConfig::CONFIG["rubyarchdir"]]
      dirs.concat(Gem.path.map { |gem_dir| File.join(gem_dir, "gems") }) if defined?(Gem)
      dirs.compact.map { |dir| directory(dir) }
    end

    # A trailing separator keeps "/app" from matching "/application".
    def directory(path)
      File.join(File.expand_path(path), "")
    end
  end
end
