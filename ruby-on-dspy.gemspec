# frozen_string_literal: true

require_relative "lib/dspy_rb/version"

Gem::Specification.new do |spec|
  spec.name = "ruby-on-dspy"
  spec.version = DSPyRb::VERSION
  spec.authors = ["Samuel Ralak"]
  spec.summary = "Ruby on DSPy: Ruby bindings for DSPy"
  spec.description = "DSPy's API in Ruby. Signatures, predictors and modules are Ruby classes; the real DSPy " \
                     "#{DSPyRb::DSPY_VERSION} runs them, in a Python process the gem installs and manages."
  spec.license = "MIT"
  spec.homepage = "https://ruby-on-dspy.ralak.co"
  spec.required_ruby_version = ">= 3.3.1"
  spec.metadata["source_code_uri"] = "https://github.com/samuelralak/ruby-on-dspy"
  spec.metadata["changelog_uri"] = "#{spec.metadata["source_code_uri"]}/blob/main/CHANGELOG.md"
  spec.metadata["documentation_uri"] = "https://ruby-on-dspy.ralak.co"
  spec.metadata["rubygems_mfa_required"] = "true"

  spec.files = Dir["lib/**/*.rb", "exe/*", "python/{pyproject.toml,uv.lock}", "python/dspy_rb/**/*.{py,json}"]
  spec.files += ["README.md", "CHANGELOG.md", "LICENSE"]
  spec.bindir = "exe"
  spec.executables = ["ruby-on-dspy"]
  spec.require_paths = ["lib"]

  spec.add_dependency "dry-configurable", "~> 1.3"
  spec.add_dependency "dry-initializer", "~> 3.1"
  spec.add_dependency "dry-struct", "~> 1.8"
  spec.add_dependency "dry-types", "~> 1.8"

  # Ruby 3.3's bundled json 2.7 ignores allow_duplicate_key: false.
  spec.add_dependency "json", ">= 2.13"
end
