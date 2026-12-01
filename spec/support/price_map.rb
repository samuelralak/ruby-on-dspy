# frozen_string_literal: true

require "zlib"

module Support
  # DSPy's bundled price map, copied whole with one made-up model priced, since DSPy refuses a map under half its size.
  module PriceMap
    MODEL = "ruby-on-dspy-made-up-model"
    INPUT = 1e-06
    OUTPUT = 2e-06

    module_function

    # Written to `path`, for LITELLM_MODEL_COST_MAP_URL to name.
    def write(path)
      found = "import importlib.util; print(importlib.util.find_spec('dspy').submodule_search_locations[0])"
      dspy, = Open3.capture2(DSPyRb::Setup::Environment.python, "-I", "-c", found)
      bundled = File.join(dspy.strip, "clients", "model_metadata", "snapshot.json.gz")
      prices = Zlib::GzipReader.open(bundled) { JSON.parse(_1.read) }
      made_up = { litellm_provider: "openai", mode: "chat", input_cost_per_token: INPUT, output_cost_per_token: OUTPUT }

      File.write(path, JSON.generate(prices.merge(MODEL => made_up)))
    end

    # What the made-up model's price makes of a call's usage.
    def cost(usage)
      (usage.prompt_tokens * INPUT) + (usage.completion_tokens * OUTPUT)
    end
  end
end
