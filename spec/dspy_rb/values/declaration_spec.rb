# frozen_string_literal: true

require "yaml"

RSpec.shared_context "with a declaration of each kind, and results" do
  let(:urgent) { DSPyRb::Types::Noul[true => "Blocked", false => "Usable"] }

  let(:severity) { DSPyRb::Types::Score["Minor", "Major", "Critical"] }

  let(:category) { DSPyRb::Types::Choice["billing" => "Payment", 2 => "Second line"] }

  let(:results) do
    {
      no: DSPyRb::Noul.new(confidence: 0.4, value: false, probability: 0.3),
      major: DSPyRb::Score.new(confidence: 0.5, value: 1.3, level: 1),
      off_rubric: DSPyRb::Score.new(confidence: 0.5, value: 3.0),
      billing: DSPyRb::Choice.new(confidence: 0.6, value: "billing"),
      second: DSPyRb::Choice.new(confidence: 0.6, value: 2),
      stray: DSPyRb::Choice.new(confidence: 0.6, value: "2")
    }
  end
end

RSpec.describe DSPyRb::Values::Declaration, "matching results" do
  include_context "with a declaration of each kind, and results"

  it "takes its own kind's, a Score's within its levels and a Choice's of its values, in case, in and grep alike" do
    found = [urgent, severity, category].map { |declared| results.select { |_, result| [result].grep(declared).any? } }

    matched = case results[:billing]
              when urgent, severity then :other
              when category then :category
              end

    expect(found.map(&:keys)).to eq([%i[no], %i[major], %i[billing second]])
    expect([matched, (results[:second] in ^(category)), (results[:stray] in ^(category))])
      .to eq([:category, true, false])
    expect { results[:no].is_a?(urgent) }.to raise_error(TypeError)
  end

  it "takes a Choice of true, false and nil, as DSPy does, matching its results by type" do
    unsure = DSPyRb::Types::Choice[true => "Yes", nil => "Unsure"]
    results = [true, nil, 1].map { DSPyRb::Choice.new(confidence: 0.5, value: _1) }

    expect(unsure.options).to eq([[true, "Yes"], [nil, "Unsure"]])
    expect(results.grep(unsure).map(&:value)).to eq([true, nil])
  end

  it "comes back equal and matching from Marshal and YAML, with no hash another process would miss" do
    kept = [Marshal.load(Marshal.dump(urgent)), YAML.unsafe_load(YAML.dump(urgent))]

    expect(kept).to eq([urgent, urgent])
    expect(kept.map { [results[:no]].grep(_1) }).to eq([[results[:no]]] * 2)
    expect(kept.map(&:instance_variables)).to all(eq([:@attributes]))
  end
end

RSpec.describe DSPyRb::Values::Declaration, "as it is made" do
  include_context "with a declaration of each kind, and results"

  it "is frozen, its options as JSON carries them, refusing by the kind alone what JSON can't carry" do
    expect([urgent, urgent.options, urgent.options.first.last]).to all(be_frozen)
    expect(DSPyRb::Types::Noul[true => { what: "Blocked" }].options).to eq([[true, { "what" => "Blocked" }]])

    expect { DSPyRb::Types::Score["Minor", :major] }
      .to raise_error(DSPyRb::Error, "DSPyRb::Types::Score's options[1] is a Symbol, which JSON cannot carry")
  end

  it "leaves nothing behind once declarations made at runtime are let go, the annotations written included" do
    count = lambda do
      GC.start
      ObjectSpace.each_object(described_class).count
    end

    before = count.call

    1_000.times { DSPyRb::Types.written(DSPyRb::Types::Choice["label #{_1}" => "Answer #{_1}"], "Pick.output") }

    expect(count.call).to be <= before + 1
  end
end

RSpec.describe DSPyRb::Values::Declaration, "inspected" do
  include_context "with a declaration of each kind, and results"

  it "reads as declared, a Noul's options in DSPy's order and a Score's levels each alone, whatever they hold" do
    shown = [
      'DSPyRb::Types::Noul[true => "Blocked", false => "Usable"]',
      'DSPyRb::Types::Score["Minor", "Major", "Critical"]',
      'DSPyRb::Types::Choice["billing" => "Payment", 2 => "Second line"]',
      'DSPyRb::Types::Score[["Minor", "Low"], ["Major", "High"]]'
    ]
    declared = [DSPyRb::Types::Noul[false => "Usable", true => "Blocked"], severity, category]

    expect([*declared, DSPyRb::Types::Score[%w[Minor Low], %w[Major High]]].map(&:inspect)).to eq(shown)
  end

  # As DSPy's own Choice["billing", "Payment"] passes one pair (adapters/types/decision.py:179-181).
  it "shows one pair given flat as the one Array given, not as two values" do
    flat = [DSPyRb::Types::Choice[%w[billing Payment]], DSPyRb::Types::Noul[[true, "Blocked"]]]

    expect(flat.map(&:inspect))
      .to eq(['DSPyRb::Types::Choice[["billing", "Payment"]]', 'DSPyRb::Types::Noul[[true, "Blocked"]]'])
  end
end
