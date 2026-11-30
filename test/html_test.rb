# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "zlib"
require_relative "fixtures/shop"

class HTMLTest < Minitest::Test
  ROOT = File.expand_path("..", __dir__)
  FIXTURES = File.expand_path("fixtures", __dir__)

  def failing_trace
    Moviola.record(include: [FIXTURES]) { Shop.new("apple" => 3).total(%w[apple kiwi]) }
  end

  # The recording inside a page, decoded the way the viewer does it.
  def embedded(html)
    type, encoding, text = html.match(%r{<script type="([^"]+)" id="moviola-trace" data-encoding="([^"]+)">(.*?)</script>}m)
                               &.captures
    refute_nil text, "the trace should be embedded in the page"
    case encoding
    when "json"
      assert_equal "application/json", type
      JSON.parse(text)
    when "gzip+base64"
      assert_equal "application/octet-stream", type
      JSON.parse(Zlib.gunzip(text.unpack1("m0")))
    else
      flunk "unknown encoding #{encoding}"
    end
  end

  def test_embeds_the_trace_in_the_documented_format
    trace = failing_trace
    data = embedded(Moviola::HTML.render(trace, root: ROOT))

    assert_equal trace.to_h(root: ROOT), data
    assert_equal "KeyError", data["error"]["class"]
  end

  def test_inlines_the_viewer_with_no_external_resources
    html = Moviola::HTML.render(failing_trace, root: ROOT)

    refute_match(/\{\{\w+\}\}/, html)
    refute_match(/<(?:script|link|img)[^>]+(?:src|href)=/i, html)
    assert_includes html, "default-src 'none'"
    assert_includes html, "Moviola.Model"
    assert_includes html, "#locals"
    assert_equal 2, html.scan("<script").size
  end

  def test_recorded_text_cannot_break_out_of_the_script_tag
    trace = Moviola::Trace.new(
      events: [Moviola::Event.new(index: 0, type: :line, path: "/x/evil.rb", line: 1, frame: 0, depth: 1,
                                  locals: { "s" => "\"</script><script>alert(1)</script><!--\"" }, value: nil)],
      frames: [Moviola::Frame.new(id: 0, parent: nil, label: "<main>", path: "/x/evil.rb", line: 1, receiver: "main")],
      result: "{{script}}", error: nil, truncated: false, started_at: Time.now, duration: 0.0,
      sources: { "/x/evil.rb" => "s = \"</script>\" # {{trace}} \\0 \\1" }
    )
    html = Moviola::HTML.render(trace, root: "/x", compress: false)

    assert_equal 2, html.scan("</script>").size
    refute_includes html, "<!--"
    data = embedded(html)
    assert_equal "{{script}}", data["result"]
    assert_equal "s = \"</script>\" # {{trace}} \\0 \\1", data["files"][0]["source"]
    assert_equal "\"</script><script>alert(1)</script><!--\"", data["events"][0]["locals"]["s"]
  end

  def test_compresses_the_recording_unless_asked_not_to
    trace = Moviola.record(include: [FIXTURES]) { 50.times { Shop.new("apple" => 3).total(%w[apple apple]) } }
    compressed = Moviola::HTML.render(trace, root: ROOT)
    plain = Moviola::HTML.render(trace, root: ROOT, compress: false)

    assert_includes compressed, 'data-encoding="gzip+base64"'
    assert_includes plain, 'data-encoding="json"'
    assert_equal embedded(plain), embedded(compressed)
    assert_operator compressed.bytesize, :<, plain.bytesize
  end

  def test_title_describes_how_the_recording_ended
    assert_match(%r{<title>KeyError in Shop#price — moviola</title>}, Moviola::HTML.render(failing_trace))

    passing = Moviola.record(include: [FIXTURES]) { Shop.new("apple" => 3).total(["apple"]) }
    assert_match(%r{<title>Recording in Shop#initialize — moviola</title>}, Moviola::HTML.render(passing))
    assert_match(%r{<title>a &lt;b&gt; &amp; c</title>}, Moviola::HTML.render(passing, title: "a <b> & c"))
  end

  def test_write_creates_the_directory_and_returns_the_path
    Dir.mktmpdir do |dir|
      path = File.join(dir, "nested", "shop.html")
      assert_equal path, Moviola::HTML.write(failing_trace, path, root: ROOT)
      assert_equal "KeyError", embedded(File.read(path))["error"]["class"]
    end
  end

  def test_the_gem_ships_the_viewer
    spec = Gem::Specification.load(File.join(ROOT, "moviola.gemspec"))
    %w[viewer.html viewer.css viewer.js model.js].each do |name|
      assert_includes spec.files, "lib/moviola/viewer/#{name}"
    end
  end
end
