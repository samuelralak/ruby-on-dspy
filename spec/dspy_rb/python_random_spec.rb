# frozen_string_literal: true

require "open3"

RSpec.describe DSPyRb::PythonRandom, :one_python do
  let(:rows) { ("a".."j").to_a }

  it "shuffles and samples in random.Random(seed)'s order, each call from a fresh Random, unlike Ruby's own" do
    script = <<~PYTHON
      import json, random
      rows = list("abcdefghij")
      shuffled = rows.copy()
      random.Random(3).shuffle(shuffled)
      print(json.dumps([shuffled, random.Random(3).sample(rows, 4)]))
    PYTHON
    orders, status = Open3.capture2(DSPyRb::Setup::Environment.python, "-I", "-c", script)
    random = described_class[3]

    expect(status).to be_success
    expect([random.shuffle(rows), random.sample(rows, 4)]).to eq(JSON.parse(orders))
    expect(random.shuffle(rows)).to eq(random.shuffle(rows))
    expect(random.shuffle(rows)).not_to eq(rows.shuffle(random: Random.new(3)))
    expect(rows).to eq(("a".."j").to_a)
  end

  it "takes an Integer seed alone, and raises Python's own error for a sample larger than the rows" do
    expect { described_class["3"] }.to raise_error(Dry::Types::ConstraintError)
    expect { described_class[3].sample(rows, 11) }.to raise_error(DSPyRb::DSPyError, /\AValueError: Sample larger/)
  end
end
