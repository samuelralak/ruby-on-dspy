# frozen_string_literal: true

require "tmpdir"

# What the specs share: the repo's paths, the made-up keys, the run's caches, the gem's settings and a value's freeze.
module Support
  ROOT = File.expand_path("../..", __dir__)
  ENVIRONMENT = ENV.fetch("DSPY_RB_ENVIRONMENT", File.join(ROOT, "tmp", "environment"))
  KEYS = {
    "OPENAI_API_KEY" => "spec-openai-key",
    "ANTHROPIC_API_KEY" => "spec-anthropic-key",
    "GEMINI_API_KEY" => "spec-gemini-key"
  }.freeze

  # The run's own folder for every cache it makes, which the run removes, so nothing is written to the home folder.
  CACHES = File.join(Dir.tmpdir, "dspy-rb-specs-#{Process.pid}")

  # Hugging Face's datasets offline, to a cache of the run's own, and drawing no progress bars.
  HUGGING_FACE = {
    "HF_HOME" => File.join(CACHES, "huggingface"),
    "HF_HUB_OFFLINE" => "1",
    "HF_DATASETS_DISABLE_PROGRESS_BARS" => "1"
  }.freeze

  module_function

  # The folders the gem's structs and named types live in, each a prefix of the paths inside it.
  def value_homes
    %w[values wire].map { File.join(ROOT, "lib", "dspy_rb", _1, "") }
  end

  # Whether nothing reachable from `value` can be changed in place.
  def frozen_through?(value)
    value.frozen? && case value
                     when Hash then value.all? { |key, item| frozen_through?(key) && frozen_through?(item) }
                     when Array then value.all? { frozen_through?(_1) }
                     else true
                     end
  end

  def configure(**settings)
    DSPyRb.configure { |config| settings.each { |name, value| config.public_send(:"#{name}=", value) } }
  end
end
