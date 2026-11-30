# frozen_string_literal: true

require "json"
require "fileutils"
require "zlib"

module Moviola
  # Turns a Trace into a single self-contained HTML file: the viewer's
  # markup, styles and scripts are inlined next to the recording, so the file
  # opens in any browser, offline, and can be attached to a bug report.
  #
  #   Moviola::HTML.write(trace, "tmp/checkout.html")
  module HTML
    VIEWER = File.expand_path("viewer", __dir__)
    SCRIPTS = %w[model.js viewer.js].freeze
    PLACEHOLDER = /\{\{(\w+)\}\}/

    module_function

    # The viewer page as a String. +root+ is passed to Trace#to_h, so paths
    # inside it are written relative; +title+ defaults to a summary of how
    # the recording ended. With +compress+ the recording is stored gzipped
    # (locals repeat a lot from step to step: a trace often shrinks 20 to 40
    # times) and the viewer inflates it with the browser's
    # DecompressionStream; without it, it's plain JSON.
    def render(trace, root: Dir.pwd, title: nil, compress: true)
      data = trace.to_h(root: root)
      parts = {
        "title" => escape(title || default_title(trace)),
        "version" => VERSION,
        "style" => asset("viewer.css"),
        "script" => SCRIPTS.map { |name| asset(name) }.join("\n"),
        "type" => compress ? "application/octet-stream" : "application/json",
        "encoding" => compress ? "gzip+base64" : "json",
        "trace" => compress ? deflate(data) : embed(data)
      }
      # One pass over the template only: placeholders that happen to appear
      # in the recording are left alone.
      asset("viewer.html").gsub(PLACEHOLDER) { parts.fetch(Regexp.last_match(1)) }
    end

    # Writes the page to +path+ (creating its directory) and returns +path+.
    def write(trace, path, **options)
      FileUtils.mkdir_p(File.dirname(path))
      File.write(path, render(trace, **options))
      path
    end

    # JSON that is safe inside <script>: with every "<" escaped, the
    # recording can't close the tag or open a comment, whatever the recorded
    # source and values contain. JSON.parse reads "<" back as "<".
    def embed(hash)
      JSON.generate(hash).gsub("<", "\\u003c")
    end

    # Gzipped JSON in base64: no "<" or "&" can appear in it.
    def deflate(hash)
      [Zlib.gzip(JSON.generate(hash), level: Zlib::BEST_COMPRESSION)].pack("m0")
    end

    def escape(text)
      text.to_s.gsub(/[&<>"']/, "&" => "&amp;", "<" => "&lt;", ">" => "&gt;", '"' => "&quot;", "'" => "&#39;")
    end

    # "KeyError in Shop#price — moviola" for a failure (the frame that
    # raised), "Recording in Shop#total — moviola" otherwise (the first one).
    def default_title(trace)
      if trace.failed?
        raised = trace.events.reverse_each.find { |event| event.type == :raise }
        "#{trace.error.klass}#{frame_label(trace, raised&.frame)} — moviola"
      else
        "Recording#{frame_label(trace, 0)} — moviola"
      end
    end

    def frame_label(trace, id)
      frame = id && trace.frames[id]
      frame ? " in #{frame.label}" : ""
    end

    def asset(name)
      File.read(File.join(VIEWER, name), encoding: Encoding::UTF_8)
    end
  end
end
