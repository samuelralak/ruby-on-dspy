# frozen_string_literal: true

require "open3"

# A spec's own Python and the settings it runs under, and a script's output on the environment's Python.
module Support
  module_function

  def fresh_python(**settings)
    saved = start_python(**settings)

    yield
  ensure
    stop_python(saved)
  end

  # The specs' settings for a Python of its own, which the next call starts; gives back the settings they replace.
  def start_python(**settings)
    DSPyRb::Runtime::Registry.shutdown
    saved = DSPyRb.config.to_h.slice(:lm, :adapter, :env, :threads, :logging, :attach, :environment)

    configure(adapter: DSPyRb::Adapter.chat, env: KEYS.merge(HUGGING_FACE), **settings)
    saved
  end

  def stop_python(saved)
    DSPyRb::Runtime::Registry.shutdown(0)
    configure(**saved)
  end

  # No LM configured for the block, as an app that sets none.
  def without_lm
    saved = DSPyRb.config.lm

    DSPyRb.config.lm = nil
    yield
  ensure
    DSPyRb.config.lm = saved
  end

  # What a script run on the environment's Python prints, as JSON.
  def python_json(script)
    printed, status = Open3.capture2(DSPyRb::Setup::Environment.python, "-I", "-c", script)

    raise "the script failed: #{status}" unless status.success?

    JSON.parse(printed)
  end
end
