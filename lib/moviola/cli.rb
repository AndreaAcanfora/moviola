# frozen_string_literal: true

require "optparse"
require_relative "../moviola"

module Moviola
  # The `moviola` command: runs a Ruby script (or a line of code) under the
  # recorder and writes the recording as an HTML viewer or as JSON.
  #
  #   moviola run checkout.rb --fast   # => tmp/moviola/checkout.html
  #   moviola -e 'p [1, 2].sum(&:x)'   # => tmp/moviola/eval.html
  #
  # Options go before the script; everything after it is passed to the
  # script in ARGV. The command exits with the script's status: 1 if it
  # raised, the code given to exit otherwise.
  class CLI
    OUT_DIR = File.join("tmp", "moviola")

    Options = Struct.new(:code, :out, :include, :exclude, :max_events, :max_inspect, :title, :quiet)

    def initialize(out: $stdout, err: $stderr)
      @out = out
      @err = err
    end

    # Runs the command with +argv+ and returns the exit status.
    def run(argv)
      argv = argv.dup
      # "run" may come before the options or after them.
      ran = argv.first == "run" && argv.shift
      options = parse(argv)
      return options if options.is_a?(Integer)

      argv.shift if !ran && options.code.nil? && argv.first == "run"
      script = options.code ? nil : argv.shift
      return usage_error("no script given (try 'moviola run script.rb' or 'moviola -e CODE')") unless script || options.code
      return usage_error("no such file: #{script}") if script && !File.file?(script)

      record(options, script, argv)
    end

    private

    def parse(argv)
      options = Options.new(include: [], exclude: [], max_events: Recorder::DEFAULT_MAX_EVENTS,
                            max_inspect: Inspector::DEFAULT_LIMIT, quiet: false)
      parser(options).order!(argv)
      options
    rescue OptionParser::ParseError => e
      usage_error(e.message)
    rescue Help => e
      @out.puts(e.message)
      0
    end

    # Raised by -h and -v to stop parsing and print +message+.
    class Help < StandardError; end

    def parser(options)
      OptionParser.new do |o|
        o.banner = "Usage: moviola [run] [options] SCRIPT [ARGS...]\n       moviola [options] -e CODE [ARGS...]"
        o.separator ""
        o.separator "Records every line SCRIPT runs and writes a viewer you can scrub back and forth."
        o.separator ""
        o.on("-e CODE", "Record CODE instead of a script") { |v| options.code = v }
        o.on("-o", "--out PATH", "Write the recording to PATH: .html (default) or .json",
             "(default: #{OUT_DIR}/SCRIPT.html)") { |v| options.out = v }
        o.on("--include DIR", "Record files under DIR (repeatable; default: current directory)") do |v|
          options.include << v
        end
        o.on("--exclude DIR", "Skip files under DIR, even inside --include (repeatable)") { |v| options.exclude << v }
        o.on("--max-events N", Integer, "Stop recording after N steps (default: #{Recorder::DEFAULT_MAX_EVENTS})") do |v|
          raise OptionParser::InvalidArgument, "#{v} (must be positive)" unless v.positive?

          options.max_events = v
        end
        o.on("--max-inspect N", Integer, "Keep at most N characters of each value (default: #{Inspector::DEFAULT_LIMIT})") do |v|
          raise OptionParser::InvalidArgument, "#{v} (must be positive)" unless v.positive?

          options.max_inspect = v
        end
        o.on("--title TEXT", "Title of the HTML page") { |v| options.title = v }
        o.on("-I DIR", "Add DIR to $LOAD_PATH (not recorded)") { |v| $LOAD_PATH.unshift(File.expand_path(v)) }
        o.on("-r LIBRARY", "Require LIBRARY before recording (not recorded)") { |v| require v }
        o.on("-q", "--quiet", "Do not print where the recording went") { options.quiet = true }
        o.on("-v", "--version", "Print the version") { raise Help, "moviola #{VERSION}" }
        o.on("-h", "--help", "Print this help") { raise Help, o.help }
      end
    end

    def usage_error(message)
      @err.puts("moviola: #{message}")
      2
    end

    def record(options, script, args)
      path = File.expand_path(script || "-e")
      sources = options.code ? { path => options.code } : {}
      recorder = Recorder.new(
        filter: PathFilter.new(include: options.include.empty? ? [Dir.pwd] : options.include, exclude: options.exclude),
        inspector: Inspector.new(limit: options.max_inspect), max_events: options.max_events, sources: sources
      )

      status = 0
      trace = as_program(script || "-e", args) do
        recorder.record do
          options.code ? eval(options.code, TOPLEVEL_BINDING.dup, path, 1) : load(path) # rubocop:disable Security/Eval
        rescue SystemExit => e
          status = e.status
          nil
        end
      end.without_result

      out = options.out || File.join(OUT_DIR, "#{script ? File.basename(script, ".rb") : "eval"}.html")
      save(trace, out, options.title || ("#{script || "-e"} — moviola" unless trace.failed?))
      report(trace, out) unless options.quiet
      trace.failed? ? 1 : status
    end

    # Runs the block with ARGV and $0 set as if +name+ had been started by
    # ruby with +args+, then puts them back. $0 is the absolute path, which
    # is also the script's __FILE__ under Kernel#load, so the usual
    # `if __FILE__ == $0` guard still runs.
    def as_program(name, args)
      saved_argv = ARGV.dup
      saved_name = $PROGRAM_NAME
      ARGV.replace(args)
      $PROGRAM_NAME = name == "-e" ? "-e" : File.expand_path(name)
      yield
    ensure
      ARGV.replace(saved_argv)
      $PROGRAM_NAME = saved_name
    end

    def save(trace, out, title)
      if File.extname(out) == ".json"
        FileUtils.mkdir_p(File.dirname(out))
        File.write(out, JSON.generate(trace.to_h))
      else
        HTML.write(trace, out, title: title)
      end
    end

    def report(trace, out)
      count = trace.events.size
      steps = "#{count} step#{"s" unless count == 1}#{" (truncated at --max-events)" if trace.truncated?}"
      if trace.failed?
        @err.puts("moviola: the program raised #{trace.error}")
        root = File.join(Dir.pwd, "")
        trace.error.backtrace.first(3).each { |line| @err.puts("    #{line.delete_prefix(root)}") }
      end
      @err.puts("moviola: recorded #{steps} → #{out}")
    end
  end
end
