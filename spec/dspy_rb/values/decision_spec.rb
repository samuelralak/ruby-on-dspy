# frozen_string_literal: true

require "yaml"

RSpec.describe DSPyRb::Values::Decision do
  # Each kind as DSPy dumps it, confidence first, a missing probability left out (adapters/types/decision.py:29-33).
  let(:dumps) do
    {
      "Noul" => { "confidence" => 0.4, "value" => false },
      "Score" => { "confidence" => 0.5, "value" => 1.3, "probabilities" => { "0" => 0.2, "010" => 0.8 }, "level" => 1 },
      "Choice" => { "confidence" => 0.6, "value" => 2, "probabilities" => { "1" => 0.4, "2" => 0.6 } }
    }
  end

  # Each as the crossing holds it, by its kind's name.
  let(:held) do
    dumps.to_h { |kind, dump| [kind, DSPyRb::Values::Types.retyped(dump, [DSPyRb::Wire::Typed[path: [], type: kind]])] }
  end

  it "is held by kind from DSPy's dump, frozen, a Score's levels read in base 10 and a Choice's labels as text" do
    noul, score, choice = held.values

    expect([noul.class, noul.value, noul.probability, score.to_f, score.probabilities, choice.probabilities])
      .to eq([DSPyRb::Noul, false, nil, 1.3, { 0 => 0.2, 10 => 0.8 }, { "1" => 0.4, "2" => 0.6 }])
    expect([noul, score, score.probabilities, choice, choice.probabilities]).to all(be_frozen)
    expect(noul).to(satisfy { _1 in { value: false, confidence: Float } })
  end

  it "goes to YAML plain, as JSON carries it, and through Marshal whole, with no hash another process would miss" do
    plain = held.transform_values { _1.to_h.transform_keys(&:to_s) }
    prediction = DSPyRb::Prediction[**held.transform_keys(&:downcase)].freeze
    loaded = [*held.values, prediction].map { Marshal.load(Marshal.dump(_1)) }

    expect(held.transform_values { YAML.safe_load(YAML.dump(_1)) }).to eq(plain)
    expect(loaded).to eq([*held.values, prediction])
    expect([*loaded, loaded.last.spend].map(&:instance_variables)).to all(eq([:@attributes]))
  end
end
