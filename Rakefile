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
