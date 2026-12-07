# frozen_string_literal: true

RSpec.describe DSPyRb, ".inspect_history" do
  it "prints the last n completed calls as DSPy prints its history to a file, but for the time no call records" do
    said = [%w[system Rules.], ["user", " Hi there\n"], %w[assistant Hello.], %w[assistant Hey.]]
    made = { id: "c1", model: "m", settings: {}, cache_hit: false, duration_ms: 1, outcome: "completed" }
    call = DSPyRb::Call.new(**made, messages: said.map { |role, text| { role:, text: } })
    sent = call.messages.first(2)
    earlier = call.new(messages: [*sent, { role: "assistant", text: "Earlier." }])
    spend = DSPyRb::Spend.new(calls: [earlier, call, call, call.new(outcome: "failed", messages: sent)])

    printed = Support.python_json(<<~PYTHON)
      import io, json
      from dspy.utils.inspect_history import pretty_print_history
      sent = [{"role": "system", "content": "Rules."}, {"role": "user", "content": " Hi there\\n"}]
      file = io.StringIO()
      pretty_print_history([{"messages": sent, "outputs": ["Hello.", "Hey."]}] * 2, 2, file=file)
      print(json.dumps(file.getvalue()))
    PYTHON

    expect { described_class.inspect_history(DSPyRb::Prediction.of({}, spend), 2) }
      .to output(printed.gsub("[Unknown time]\n\n", "")).to_stdout
  end
end

RSpec.describe DSPyRb, ".inspect_history of a call holding a key" do
  it "hides it, as a call's inspect does, since a printed history lands in logs" do
    made = { id: "c1", model: "m", settings: {}, cache_hit: false, duration_ms: 1, outcome: "completed" }
    said = [{ role: "user", text: "api_key=sk-abcdefghijklmnopqrstuvwx" }, { role: "assistant", text: "Done." }]
    spend = DSPyRb::Spend.new(calls: [DSPyRb::Call.new(**made, messages: said)])

    expect { described_class.inspect_history(spend) }.to output(/\[hidden\]/).to_stdout
    expect { described_class.inspect_history(spend) }.not_to output(/abcdefghij/).to_stdout
  end
end

RSpec.describe DSPyRb, ".inspect_history given what spent nothing" do
  it "refuses it, naming its class" do
    expect { described_class.inspect_history([]) }
      .to raise_error(DSPyRb::Error, "DSPyRb.inspect_history reads a Prediction or a Spend, not an Array")
  end
end
