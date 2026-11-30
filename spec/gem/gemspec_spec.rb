# frozen_string_literal: true

require "open3"

RSpec.describe "The gem" do
  it "builds without a warning" do
    Dir.mktmpdir do |folder|
      gem = File.join(folder, "dspy-rb.gem")
      output, status = Open3.capture2e("gem", "build", "dspy-rb.gemspec", "--output", gem, chdir: Support::ROOT)

      expect(status).to be_success
      expect(output).not_to include("WARNING")
    end
  end

  it "ships the file its name loads" do
    gem = Gem::Specification.load(File.join(Support::ROOT, "dspy-rb.gemspec"))

    expect(gem.files).to include("lib/dspy-rb.rb")
  end
end

RSpec.describe "The gem", "by its own name" do
  # A fresh run of this Ruby, outside the repo and outside Bundler's environment, so only the load path given finds
  # the gem.
  def loaded(*arguments, environment: {})
    Dir.mktmpdir do |folder|
      output, status = Bundler.with_unbundled_env do
        Open3.capture2e(environment, RbConfig.ruby, *arguments, chdir: folder)
      end

      expect(status).to be_success, output
      output
    end
  end

  it "runs each Ruby where nothing but the load path given finds the gem" do
    script = 'begin; require "dspy-rb"; print "found"; rescue LoadError; print "not found"; end'

    expect(loaded("-e", script)).to eq("not found")
  end

  it "loads with require \"dspy-rb\" alone" do
    lib = File.join(Support::ROOT, "lib")

    expect(loaded("-I", lib, "-e", 'require "dspy-rb"; print defined?(DSPyRb::LM)')).to eq("constant")
  end

  # Bundler requires a gem a Gemfile names with no require: by that name, else with its dash as a slash, and
  # skips it silently when neither loads (bundler's runtime.rb:58-69).
  it "loads under Bundler.require from a Gemfile that names it alone, as a Rails app's does" do
    environment = { "BUNDLE_GEMFILE" => File.join(Support::ROOT, "Gemfile") }
    script = "require 'bundler/setup'; Bundler.require; print defined?(DSPyRb::LM)"

    expect(loaded("-e", script, environment:)).to eq("constant")
  end
end
