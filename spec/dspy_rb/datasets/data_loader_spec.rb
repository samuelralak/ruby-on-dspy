# frozen_string_literal: true

require "open3"

RSpec.describe DSPyRb::DataLoader, "reading files", :one_python do
  let(:fixtures) { File.join(Support::ROOT, "spec", "fixtures", "data") }

  let(:taken) { { fields: %i[ticket priority], input_keys: [:ticket] } }

  def read(kind)
    described_class.public_send(:"from_#{kind}", Pathname(fixtures).join("tickets.#{kind}"), **taken)
  end

  it "reads a CSV, a JSON lines and a Parquet file at a Pathname as DSPy does, with the fields and input keys given" do
    read = %w[csv json parquet].map { read(_1) }

    expect(read.map { _1.first.to_h }).to eq([{ ticket: "The export button crashes the app.", priority: 2 }] * 3)
    expect(read.map(&:size)).to eq([4, 3, 2])
    expect(read.map { _1.first.input_keys }).to eq([[:ticket]] * 3)
  end

  it "loads a Hugging Face dataset by split, or as one list when one is named, a relative path or Pathname in full" do
    every = Dir.chdir(fixtures) { described_class.from_huggingface("hub", input_keys: [:text]) }
    named = described_class.from_huggingface(Pathname(fixtures).join("hub"), split: "test", fields: [:text])

    expect(every.transform_values(&:size)).to eq(train: 2, test: 1)
    expect(every[:train].first.inputs.to_h).to eq(text: "Where is my card?")
    expect(named.map(&:to_h)).to eq([{ text: "Can I change my PIN?" }])
  end

  it "refuses a column a reader of Example would hide, naming fields: to leave it out" do
    path = File.join(fixtures, "classes.csv")
    hidden = "a loaded column named class would be hidden by DSPyRb::Example#class: leave it out with fields:"

    expect { described_class.from_csv(path) }.to raise_error(DSPyRb::Error, hidden)
    expect(described_class.from_csv(path, fields: [:text]).map(&:to_h)).to eq([{ text: "Where is my card?" }])
  end
end

RSpec.describe DSPyRb::DataLoader, "sampling", :one_python do
  let(:rows) { (0...10).map { DSPyRb::Example[n: _1] } }

  # Each order DSPy's own, as the parity harness's data case shows.
  it "splits and samples the rows given, the same for one random_state, by a share or by counts" do
    splits = [0, 0, 1].map { described_class.train_test_split(rows, train_size: 0.8, random_state: _1) }
    sampled = described_class.sample(rows, 4)

    expect([splits[0] == splits[1], splits[0] == splits[2], splits[0].transform_values(&:size)])
      .to eq([true, false, { train: 8, test: 2 }])
    expect(described_class.train_test_split(rows, train_size: 3, test_size: 2).transform_values(&:size))
      .to eq(train: 3, test: 2)
    expect([sampled.size, sampled - rows, sampled.uniq.size]).to eq([4, [], 4])
  end

  it "raises DSPy's own error for a size it refuses" do
    expect { described_class.train_test_split(rows, train_size: 1.5) }
      .to raise_error(DSPyRb::DSPyError, /\AValueError: Invalid `train_size`/)
  end
end

RSpec.describe DSPyRb::DataLoader, "refusing an argument" do
  let(:rows) { [DSPyRb::Example[n: 1]] }

  it "refuses one of a type DSPy's loader takes not, naming the call and where it departs" do
    expect { described_class.from_csv("tickets.csv", fields: :ticket) }
      .to raise_error(DSPyRb::Error, "DataLoader.from_csv cannot take fields as given")

    expect { described_class.from_json("tickets.json", input_keys: [:ticket, nil]) }
      .to raise_error(DSPyRb::Error, "DataLoader.from_json cannot take input_keys[1] as given")

    expect { described_class.from_csv("tickets.csv", fields: [Object.new]) }
      .to raise_error(DSPyRb::Error, "DataLoader.from_csv cannot take fields[0] as given")

    expect { described_class.from_huggingface(5) }
      .to raise_error(DSPyRb::Error, "DataLoader.from_huggingface cannot take dataset_name as given")

    expect { described_class.from_huggingface("hub", "train", [Time.at(0)]) }.to raise_error(
      DSPyRb::Error,
      "DataLoader.from_huggingface's arguments[1][0] is a Time, which JSON cannot carry"
    )
  end

  it "refuses a count, a size or a random_state of a type DSPy's draws take not, naming the call" do
    expect { described_class.sample(rows, "4") }
      .to raise_error(DSPyRb::Error, "DataLoader.sample takes an Integer count, not a String")

    expect { described_class.train_test_split(rows, test_size: "0.2") }.to raise_error(
      DSPyRb::Error,
      "DataLoader.train_test_split takes test_size as an Integer or a Float, not a String"
    )

    expect { described_class.train_test_split(rows, random_state: 1.5) }
      .to raise_error(DSPyRb::Error, "DataLoader.train_test_split takes random_state as an Integer, not a Float")
  end
end

RSpec.describe DSPyRb::DataLoader, "and DSPy's own" do
  # Each Ruby keyword's name, and how many it takes by place alone, each named for what it holds, as no caller names it.
  def taken(parameters)
    keywords = parameters.filter_map { |kind, name| name.to_s if %i[key keyreq].include?(kind) }

    [keywords, parameters.count { |kind, _| kind == :req }]
  end

  # DSPy's options, the parameters it gives a default or takes by keyword alone, and those it takes by place alone.
  it "takes DSPy's own options for each of its methods as keywords, no more and no fewer, and as many by place" do
    dspys = Support.python_json(<<~PYTHON)
      import inspect, json
      from dspy.datasets import DataLoader
      option = lambda p: p.kind == p.KEYWORD_ONLY or (p.kind == p.POSITIONAL_OR_KEYWORD and p.default is not p.empty)
      placed = lambda p: p.name != "self" and p.kind in (p.POSITIONAL_ONLY, p.POSITIONAL_OR_KEYWORD) and p.default is p.empty
      taken = lambda ps: [[p.name for p in ps if option(p)], sum(1 for p in ps if placed(p))]
      methods = ["from_huggingface", "from_csv", "from_json", "from_parquet", "sample", "train_test_split"]
      print(json.dumps({m: taken(inspect.signature(getattr(DataLoader, m)).parameters.values()) for m in methods}))
    PYTHON
    rubys = dspys.keys.to_h { [_1, taken(described_class.method(_1).parameters)] }

    expect(rubys).to eq(dspys)
  end
end
