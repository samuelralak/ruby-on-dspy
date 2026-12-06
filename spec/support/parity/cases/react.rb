# frozen_string_literal: true

module Parity
  module Cases
    WEATHER_CALL = [{ name: "get_weather", args: { city: "Paris" } }].freeze

    # ReAct: reshaped text, tools' values and errors, a forced submit, a replaced leaf, and a tool's own predictor call.
    REACT = [
      Case.new(
        name: "a ReAct whose signature's text cleandoc reshapes",
        reference: "react.reshaped",
        program: -> { Programs.react(Programs::GetWeather, signature: Programs::Reshaped) },
        runs: WEATHER,
        script: turns(WEATHER_CALL),
        adapter: DSPyRb::Adapter.chat,
        controls: [Control.new(name: "the text put on its leaf, not its signature", reference: "react.reshaped.leaf")]
      ),
      Case.new(
        name: "tools giving a list, a Hash and a number",
        reference: "react.values",
        program: -> { Programs.react(Programs::Passages, Programs::Facts, Programs::Count) },
        runs: WEATHER,
        script: [
          turn(SUBMIT, match: "the Moon"),
          turn([{ name: "passages", args: {} }, { name: "facts", args: {} }, { name: "count", args: {} }])
        ],
        adapter: DSPyRb::Adapter.chat
      ),
      Case.new(
        name: "a tool giving a Prediction, the history's messages a list",
        reference: "react.predicting",
        program: -> { Programs.react(Programs::LookUp) },
        runs: WEATHER,
        script: [turn(SUBMIT, match: "Prediction("), turn([{ name: "look_up", args: { query: "tides" } }])],
        adapter: DSPyRb::Adapter.chat
      ),
      Case.new(
        name: "a raising tool, its traceback a function's",
        reference: "react.raising",
        program: -> { Programs.react(Programs::GetWeather) },
        runs: WEATHER,
        script: [turn(SUBMIT, match: "no such city"), turn([{ name: "get_weather", args: { city: "Nowhere" } }])],
        adapter: DSPyRb::Adapter.chat,
        tracebacks: true
      ),
      Case.new(
        name: "a tool called without its argument, Python's own error",
        reference: "react.raising",
        program: -> { Programs.react(Programs::GetWeather) },
        runs: WEATHER,
        script: [turn(SUBMIT, match: "missing 1 required"), turn([{ name: "get_weather", args: {} }])],
        adapter: DSPyRb::Adapter.chat,
        tracebacks: true
      ),
      Case.new(
        name: "max_iters reached, then a forced submit",
        reference: "react.forced",
        program: -> { Programs.react(Programs::GetWeather, max_iters: 1) },
        runs: WEATHER,
        script: [turn(SUBMIT, match: "No turns remain"), turn(WEATHER_CALL)],
        adapter: DSPyRb::Adapter.chat
      ),
      Case.new(
        name: "a ReAct in a Module, its leaf's text replaced",
        reference: "react.module",
        program: -> { Programs::Agent.new },
        runs: [Run.new(inputs: WEATHER.first.inputs, texts: { "agent.react" => "Use the tools, then answer." })],
        script: turns(WEATHER_CALL),
        adapter: DSPyRb::Adapter.chat
      ),
      Case.new(
        name: "a tool's own predictor, its call between the turns",
        reference: "react.nested",
        program: -> { Programs.react(Programs::AskExpert) },
        runs: WEATHER,
        script: [
          turn(SUBMIT, match: "Cold front."),
          { match: "`briefing`", fields: { briefing: "Cold front." } },
          turn([{ name: "ask_expert", args: { topic: "Paris weather" } }])
        ],
        adapter: DSPyRb::Adapter.chat,
        judges: [nil]
      )
    ].freeze
  end
end
