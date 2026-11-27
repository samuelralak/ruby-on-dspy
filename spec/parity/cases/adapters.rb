# frozen_string_literal: true

module Parity
  module Cases
    # Each adapter, DSPy's implicit one, and the JSON fallback.
    ADAPTERS = [
      Case.new(
        name: "the chat adapter",
        reference: "adapter",
        program: -> { DSPyRb::Predict["question -> answer"] },
        runs: HAMLET,
        script: ANSWERED,
        adapter: DSPyRb::Adapter.chat,
        controls: [Control.new(name: "the JSON adapter in its place", adapter: DSPyRb::Adapter.json)]
      ),
      Case.new(
        name: "the JSON adapter",
        reference: "adapter",
        program: -> { DSPyRb::Predict["question -> answer"] },
        runs: HAMLET,
        script: ANSWERED,
        adapter: DSPyRb::Adapter.json,
        controls: [Control.new(name: "the chat adapter in its place", adapter: DSPyRb::Adapter.chat)]
      ),
      Case.new(
        name: "the XML adapter",
        reference: "adapter",
        program: -> { DSPyRb::Predict["question -> answer"] },
        runs: HAMLET,
        script: ANSWERED,
        adapter: DSPyRb::Adapter.xml,
        controls: [Control.new(name: "the chat adapter in its place", adapter: DSPyRb::Adapter.chat)]
      ),
      Case.new(
        name: "DSPy's implicit adapter",
        reference: "adapter",
        program: -> { DSPyRb::Predict["question -> answer"] },
        runs: HAMLET,
        script: ANSWERED,
        controls: [Control.new(name: "the chat adapter in its place", adapter: DSPyRb::Adapter.chat)]
      ),
      Case.new(
        name: "the chat adapter falls back to JSON",
        reference: "adapter",
        program: -> { DSPyRb::Predict["question -> answer"] },
        runs: HAMLET,
        script: [{ match: "[[ ## completed ## ]]", text: "Not in the chat format." }, *ANSWERED],
        adapter: DSPyRb::Adapter.chat,
        controls: [
          Control.new(
            name: "the fallback turned off",
            adapter: DSPyRb::Adapter.chat(use_json_adapter_fallback: false),
            differs: "raised AdapterParseError"
          )
        ]
      )
    ].freeze
  end
end
