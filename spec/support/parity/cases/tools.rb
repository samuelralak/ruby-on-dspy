# frozen_string_literal: true

module Parity
  module Cases
    WEATHER = [Run.new(inputs: { question: "Weather in Paris?" })].freeze

    # The five tools' calls, all in the first turn; an int as the model may send it among them.
    FIVE_CALLS = [
      { name: "get_weather", args: { city: "Paris" } },
      { name: "search_docs", args: { query: "tides", limit: 2.0, tags: ["sea"] } },
      { name: "book_room", args: { name: "Ann", nights: 2, kind: "double" } },
      { name: "what_time", args: {} },
      { name: "untyped", args: { first: [1, 2] } }
    ].freeze

    SUBMIT = [{ name: "submit", args: { answer: "Sunny" } }].freeze

    # A tool read otherwise than Ruby's, each the first way the model's requests then differ.
    TOOL_CONTROLS = [
      Control.new(name: "a default left out", reference: "react.five.required"),
      Control.new(name: "an int read as a float", reference: "react.five.float"),
      Control.new(name: "the arguments reordered", reference: "react.five.reordered"),
      Control.new(name: "the description cleaned", reference: "react.five.cleaned")
    ].freeze

    # A turn's reply: its thought and calls in the chat format's text, or natively beside its thought.
    def self.turn(calls, match: "", native: false)
      return { match:, fields: { next_thought: "Next." }, tool_calls: calls } if native

      { match:, fields: { next_thought: "Next.", tool_calls: { tool_calls: calls } } }
    end

    # Each tool's calls in a turn, then submit once "Sunny in Paris" comes back, newest first.
    def self.turns(calls, native: false)
      [turn(SUBMIT, match: "Sunny in Paris", native:), turn(calls, native:)]
    end

    # The adapters, each with whether it calls tools natively.
    ADAPTED = [
      [DSPyRb::Adapter.chat, "the chat adapter", false],
      [DSPyRb::Adapter.json, "the JSON adapter", true],
      [nil, "DSPy's implicit adapter", true]
    ].freeze

    # The two OpenAI shapes, Responses first, which DSPy picks for an OpenAI model as docs examples name it.
    SHAPES = [[{}, "Responses"], [{ model_type: "chat" }, "Chat Completions"]].freeze

    # The five tools in ReAct, whole runs, by text under the chat adapter and natively under the JSON and implicit ones,
    # on each shape; a tool read otherwise in each control.
    TOOLS = ADAPTED.product(SHAPES).map do |(adapter, by, native), (options, on)|
      Case.new(
        {
          name: "five Ruby tools in ReAct under #{by} on #{on}",
          reference: "react.five",
          program: -> { Programs.react(*Programs::FIVE) },
          runs: WEATHER,
          script: turns(FIVE_CALLS, native:),
          options:,
          adapter:,
          controls: adapter&.kind == "json" && options.empty? ? TOOL_CONTROLS : []
        }.compact
      )
    end.freeze
  end
end
