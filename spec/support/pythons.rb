# frozen_string_literal: true

require "open3"
require "tempfile"

# A spec's own Python and the settings it runs under, and a script's output on the environment's Python.
module Support
  module_function

  # Starts the Python the settings name now, its output going nowhere: DSPy's optimizers print as they run.
  def started_unheard
    unheard { DSPyRb.start }
  end

  # What a Python started in the block wrote to stderr, its own exit included; stderr is put back after.
  def logged
    saved = $stderr.dup

    Tempfile.create("stderr") do |file|
      $stderr.reopen(file)
      yield
      DSPyRb::Runtime::Registry.shutdown(0)
      $stderr.reopen(saved)
      File.read(file.path)
    end
  ensure
    $stderr.reopen(saved)
  end

  # The block with stderr on the null device, which a Python started in it inherits; stderr is put back after.
  def unheard
    saved = $stderr.dup

    $stderr.reopen(File::NULL)
    yield
  ensure
    $stderr.reopen(saved)
    saved.close
  end

  def fresh_python(**settings)
    saved = start_python(**settings)

    yield
  ensure
    stop_python(saved)
  end

  # Runs `example` on `host`'s played Python, stubbed in a mock scope of its own: an around hook has none.
  def played(host, example, lm: Host::TASK)
    RSpec::Mocks.with_temporary_scope do
      allow(DSPyRb::Runtime::Startup).to receive(:start) { host.python }

      fresh_python(lm:, &example)
    end
  end

  # The specs' settings for a Python of its own, which the next call starts; gives back the settings they replace.
  def start_python(**settings)
    DSPyRb::Runtime::Registry.shutdown
    saved = DSPyRb.config.to_h.slice(:lm, :adapter, :env, :threads, :logging, :environment, :cache)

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
