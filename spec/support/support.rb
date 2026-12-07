# frozen_string_literal: true

require "tmpdir"

# What the specs share: the repo's paths, the made-up keys, the run's caches and the gem's settings.
module Support
  ROOT = File.expand_path("../..", __dir__)
  ENVIRONMENT = ENV.fetch("RUBY_ON_DSPY_ENVIRONMENT", File.join(ROOT, "tmp", "environment"))
  KEYS = {
    "OPENAI_API_KEY" => "spec-openai-key",
    "ANTHROPIC_API_KEY" => "spec-anthropic-key",
    "GEMINI_API_KEY" => "spec-gemini-key",
    "TYPESAFE_API_KEY" => "spec-typesafe-key"
  }.freeze

  # The run's own folder for every cache it makes, which the run removes, so nothing is written to the home folder.
  CACHES = File.join(Dir.tmpdir, "ruby-on-dspy-specs-#{Process.pid}")

  # Hugging Face's datasets offline, to a cache of the run's own, and drawing no progress bars, nor DSPy's own.
  HUGGING_FACE = {
    "HF_HOME" => File.join(CACHES, "huggingface"),
    "HF_HUB_OFFLINE" => "1",
    "HF_DATASETS_DISABLE_PROGRESS_BARS" => "1",
    "TQDM_DISABLE" => "1"
  }.freeze

  module_function

  # The folders the gem's structs and named types live in, each a prefix of the paths inside it.
  def value_homes
    %w[values wire].map { File.join(ROOT, "lib", "dspy_rb", _1, "") }
  end

  def configure(**settings)
    DSPyRb.configure { |config| settings.each { |name, value| config.public_send(:"#{name}=", value) } }
  end
end
