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

  it "raises Python's own error for a count the rows cannot give, a negative one too" do
    [11, -1].each do |count|
      expect { described_class[3].sample(rows, count) }
        .to raise_error(DSPyRb::DSPyError, "ValueError: Sample larger than population or is negative")
    end
  end
end

RSpec.describe DSPyRb::PythonRandom, "refusing an argument" do
  let(:rows) { ("a".."j").to_a }

  it "takes an Integer seed and count alone, and rows as an Array, naming the call" do
    expect { described_class["3"] }.to raise_error(DSPyRb::Error, "PythonRandom takes an Integer seed, not a String")
    expect { described_class[nil] }.to raise_error(DSPyRb::Error, "PythonRandom takes an Integer seed, not nil")
    expect { described_class.new(1.5) }.to raise_error(DSPyRb::Error, "PythonRandom takes an Integer seed, not a Float")

    expect { described_class[3].sample(rows, 1.5) }
      .to raise_error(DSPyRb::Error, "PythonRandom#sample takes an Integer count, not a Float")

    expect { described_class[3].shuffle(rows.to_h { [_1, _1] }) }
      .to raise_error(DSPyRb::Error, "rows come as an Array, not a Hash")
  end
end
