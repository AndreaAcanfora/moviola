# frozen_string_literal: true

require "json"
require "time"

module Moviola
  # The exception that escaped the recorded block.
  ErrorInfo = Data.define(:klass, :message, :backtrace) do
    def self.from(exception, filter, sources = {})
      backtrace = (exception.backtrace || []).select do |entry|
        path = entry[/\A(.+?):\d+:/, 1]
        sources.key?(path) || filter.record?(path)
      end
      new(klass: exception.class.name.to_s, message: exception.message.to_s, backtrace: backtrace)
    end

    def to_s
      "#{klass}: #{message}"
    end
  end

  # Everything a recording produced: the steps, the frames they ran in, the
  # source of every file they touched and how the block ended.
  class Trace
    FORMAT = "moviola/1"

    attr_reader :events, :frames, :result, :error, :started_at, :duration

    def initialize(events:, frames:, result:, error:, truncated:, started_at:, duration:, sources: nil)
      @events = events.freeze
      @frames = frames.freeze
      @result = result
      @error = error
      @truncated = truncated
      @started_at = started_at
      @duration = duration
      @known_sources = sources || {}
    end

    def truncated?
      @truncated
    end

    def failed?
      !error.nil?
    end

    # A copy of this trace that ended with +error+ (an ErrorInfo) and no
    # result: a test framework catches the failure of a test itself, so the
    # recorder never sees it escape.
    def with_error(error)
      copy(result: nil, error: error)
    end

    # A copy of this trace with no result: a script run by the moviola
    # command has nothing worth showing as one (Kernel#load returns true).
    def without_result
      copy(result: nil)
    end

    # Recorded files, in order of first appearance.
    def paths
      @paths ||= (events.map(&:path) + frames.map(&:path)).uniq.freeze
    end

    # path => source text, read once from disk the first time it's needed
    # (nil for files that no longer exist). Text passed as +sources+ to
    # ::new wins over the disk.
    def sources
      @sources ||= paths.to_h { |path| [path, @known_sources.fetch(path) { read_source(path) }] }.freeze
    end

    # A plain Hash in the "moviola/1" format. Paths are written relative to
    # +root+ when they're inside it, so a trace shared in a bug report does
    # not leak the layout of the machine it was recorded on.
    def to_h(root: Dir.pwd)
      index = paths.each_with_index.to_h
      root = File.join(File.expand_path(root), "")
      {
        "format" => FORMAT,
        "ruby" => "#{RUBY_ENGINE} #{RUBY_VERSION}",
        "started_at" => started_at.getutc.iso8601(3),
        "duration" => duration.round(6),
        "truncated" => truncated?,
        "result" => result,
        "error" => error && { "class" => error.klass, "message" => error.message,
                              "backtrace" => error.backtrace.map { |line| line.delete_prefix(root) } },
        "files" => paths.map { |path| { "path" => path.delete_prefix(root), "source" => sources[path] } },
        "frames" => frames.map { |frame| frame_hash(frame, index) },
        "events" => events.map { |event| event_hash(event, index) }
      }
    end

    def to_json(*args)
      to_h.to_json(*args)
    end

    # Rebuilds a Trace from a Hash produced by #to_h (or its JSON). Paths
    # stay as they were written, relative or not.
    def self.from_h(hash)
      format = hash["format"]
      raise Error, "unsupported trace format: #{format.inspect}" unless format == FORMAT

      files = hash.fetch("files")
      path = ->(i) { files.fetch(i).fetch("path") }
      error = hash["error"]
      new(
        events: hash.fetch("events").each_with_index.map do |e, i|
          Event.new(index: i, type: e.fetch("type").to_sym, path: path.call(e.fetch("file")), line: e.fetch("line"),
                    frame: e["frame"], depth: e.fetch("depth"), locals: e["locals"], value: e["value"])
        end,
        frames: hash.fetch("frames").map do |f|
          Frame.new(id: f.fetch("id"), parent: f["parent"], label: f.fetch("label"), path: path.call(f.fetch("file")),
                    line: f.fetch("line"), receiver: f["receiver"])
        end,
        result: hash["result"],
        error: error && ErrorInfo.new(klass: error.fetch("class"), message: error.fetch("message"),
                                      backtrace: error.fetch("backtrace", [])),
        truncated: hash.fetch("truncated", false),
        started_at: Time.iso8601(hash.fetch("started_at")),
        duration: hash.fetch("duration"),
        sources: files.to_h { |file| [file.fetch("path"), file["source"]] }
      )
    end

    def self.parse(json)
      from_h(JSON.parse(json))
    end

    private

    def copy(**changes)
      self.class.new(events: events, frames: frames, result: result, error: error, truncated: truncated?,
                     started_at: started_at, duration: duration, sources: @known_sources, **changes)
    end

    def read_source(path)
      File.read(path, encoding: Encoding::UTF_8).scrub
    rescue SystemCallError
      nil
    end

    def frame_hash(frame, index)
      { "id" => frame.id, "parent" => frame.parent, "label" => frame.label, "file" => index.fetch(frame.path),
        "line" => frame.line, "receiver" => frame.receiver }
    end

    def event_hash(event, index)
      hash = { "type" => event.type.to_s, "file" => index.fetch(event.path), "line" => event.line,
               "frame" => event.frame, "depth" => event.depth }
      hash["locals"] = event.locals if event.locals
      hash["value"] = event.value if event.value
      hash
    end
  end
end
