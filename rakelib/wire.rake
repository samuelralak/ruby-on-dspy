# frozen_string_literal: true

desc "Write the wire's definition for Python: python/dspy_rb/wire/wire.json and its typed views, shapes.py"

task :wire do
  require_relative "../lib/dspy_rb"
  require_relative "wire/manifest"
  DSPyRb::Wire::Manifest.write
end
