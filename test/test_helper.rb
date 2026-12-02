# frozen_string_literal: true

require "minitest/autorun"
require "moviola"

require "zlib"
require "json"

# Reads the recording back out of a viewer page written by Moviola::HTML.
def recording_in_page(html)
  encoding, text = html.match(%r{id="moviola-trace" data-encoding="([^"]+)">(.*?)</script>}m)&.captures
  raise "no recording in the page" unless text

  JSON.parse(encoding == "json" ? text : Zlib.gunzip(text.unpack1("m0")))
end
