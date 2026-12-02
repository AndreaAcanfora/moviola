# frozen_string_literal: true

require "rake/testtask"

Rake::TestTask.new(:test) do |t|
  t.libs << "test" << "lib"
  t.test_files = FileList["test/**/*_test.rb"]
  t.warning = true
end

desc "Run the viewer's JavaScript tests with Node"
task :viewer do
  sh "node", "--test", *FileList["test/viewer/*.test.js"]
end

task default: :test

desc "Record examples/checkout.rb into docs/demo.html, the demo page"
task :demo do
  ruby "-Ilib", "exe/moviola", "run", "-q", "--title", "moviola demo: KeyError in Cart#tax_rate",
       "-o", "docs/demo.html", "examples/checkout.rb" do |_ok, status|
    # The example raises on purpose: exit status 1 is the expected outcome.
    abort "demo: unexpected exit status #{status.exitstatus}" unless status.exitstatus == 1
  end
end
