# frozen_string_literal: true

require "json"
require "fileutils"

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
    # the recording ended.
    def render(trace, root: Dir.pwd, title: nil)
      parts = {
        "title" => escape(title || default_title(trace)),
        "version" => VERSION,
        "style" => asset("viewer.css"),
        "script" => SCRIPTS.map { |name| asset(name) }.join("\n"),
        "trace" => embed(trace.to_h(root: root))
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
