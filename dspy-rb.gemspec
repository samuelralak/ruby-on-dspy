# frozen_string_literal: true

require_relative "lib/dspy_rb/version"

Gem::Specification.new do |spec|
  spec.name = "dspy-rb"
  spec.version = DSPyRb::VERSION
  spec.authors = ["Samuel Ralak"]
  spec.summary = "Ruby on DSPy: Python DSPy from Ruby, in a Python process the gem manages"
  spec.description = "Binds Python DSPy #{DSPyRb::DSPY_VERSION}; it is not DSPy.rb. Ruby describes signatures, " \
                     "predictors and LMs; real DSPy builds and runs them."
  spec.license = "MIT"
  spec.homepage = "https://github.com/samuelralak/ruby-on-dspy"
  spec.required_ruby_version = ">= 3.2"
  spec.metadata["homepage_uri"] = spec.homepage
  spec.metadata["source_code_uri"] = spec.homepage
  spec.metadata["changelog_uri"] = "#{spec.homepage}/blob/main/README.md"
  spec.metadata["rubygems_mfa_required"] = "true"

  spec.files = Dir["lib/**/*.rb", "exe/*", "python/{pyproject.toml,uv.lock}", "python/dspy_rb/**/*.{py,json}"]
  spec.files += ["README.md", "LICENSE"]
  spec.bindir = "exe"
  spec.executables = ["dspy-rb"]
  spec.require_paths = ["lib"]

  spec.add_dependency "dry-configurable", "~> 1.3"
  spec.add_dependency "dry-initializer", "~> 3.1"
  spec.add_dependency "dry-struct", "~> 1.8"
  spec.add_dependency "dry-types", "~> 1.8"
  # Ruby 3.2's bundled json 2.7.2 ignores allow_duplicate_key: false.
  spec.add_dependency "json", ">= 2.13"
end
