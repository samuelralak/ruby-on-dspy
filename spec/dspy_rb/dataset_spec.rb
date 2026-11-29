# frozen_string_literal: true

RSpec.describe DSPyRb::Dataset, "as a module" do
  it "holds DSPy's loaders, apart from the value a load gives, which loads nothing" do
    expect(described_class).to be_instance_of(Module)
    expect(described_class.singleton_methods).to contain_exactly(:hot_pot_qa, :gsm8k, :math, :colors)
    expect(DSPyRb::Values::Dataset).not_to respond_to(:gsm8k)
  end
end

RSpec.describe DSPyRb::Dataset, "loaded on a host" do
  include Support::LoadingHost

  around { |example| fresh_python(attach: loading_host.attach, lm: DSPyRb::LM.host(:task), &example) }

  it "asks for DSPy's dataset by its class's name, with the options DSPy takes, and reads every split it gave" do
    dataset = described_class.hot_pot_qa(train_seed: 1, train_size: 5, eval_seed: 2023, dev_size: 50, test_size: 0)

    expect(sources).to eq(
      [{ name: "hot_pot_qa", train_seed: 1, train_size: 5, eval_seed: 2023, dev_size: 50, test_size: 0 }]
    )
    expect([dataset.class, dataset.train.map(&:to_h), dataset.train.first.input_keys, dataset.dev])
      .to eq([DSPyRb::Values::Dataset, [{ color: "teal", dspy_split: "train" }, {}], [:color], []])
    expect { dataset.test }.to raise_error(DSPyRb::DSPyError, "AttributeError: no _test")
  end

  it "asks for each of DSPy's datasets by its own options, each giving the value a load gives" do
    gsm8k = described_class.gsm8k
    math = described_class.math(subset: "algebra")
    colors = described_class.colors(sort_by_suffix: false, input_keys: [:color])

    expect([gsm8k, math, colors].map(&:class)).to eq([DSPyRb::Values::Dataset] * 3)
    expect(sources).to eq(
      [
        { name: "gsm8k" },
        { name: "math", subset: "algebra" },
        { name: "colors", sort_by_suffix: false, input_keys: ["color"] }
      ]
    )
    expect { described_class.math }.to raise_error(ArgumentError, /subset/)
  end
end

RSpec.describe DSPyRb::Dataset, "given an option DSPy's dataset takes not" do
  include Support::LoadingHost

  around { |example| fresh_python(attach: loading_host.attach, lm: DSPyRb::LM.host(:task), &example) }

  it "refuses it, or one not of its type, naming the call, and asks for no load" do
    expect { described_class.colors(train_sise: 5) }.to raise_error(DSPyRb::Error, "Dataset.colors takes no train_sise")
    expect { described_class.colors(name: "hot_pot_qa") }.to raise_error(DSPyRb::Error, "Dataset.colors takes no name")

    expect { described_class.colors(train_size: 2.0) }
      .to raise_error(DSPyRb::Error, "Dataset.colors cannot take train_size as given")

    expect { described_class.colors(input_keys: :color) }
      .to raise_error(DSPyRb::Error, "Dataset.colors cannot take input_keys as given")

    expect { described_class.colors(input_keys: [:color, Object.new]) }
      .to raise_error(DSPyRb::Error, "Dataset.colors cannot take input_keys[1] as given")

    expect { described_class.colors(**{ 1 => 2 }) }
      .to raise_error(DSPyRb::Error, "Dataset.colors takes a name as a String or a Symbol, not an Integer")

    expect(sources).to eq([])
  end
end

RSpec.describe DSPyRb::Dataset, "as DSPy loads it", :one_python do
  it "loads Colors, which needs no download, its splits DSPy's own and its test split DSPy's error" do
    colors = described_class.colors(sort_by_suffix: false, train_size: 4, input_keys: [:color])

    expect([colors.train.size, colors.dev.size, colors.train.first.input_keys]).to eq([4, 55, [:color]])
    expect(colors.train.first.keys).to eq([:color])
    expect { colors.test }.to raise_error(DSPyRb::DSPyError, /\AAttributeError: 'Colors' object has no attribute/)
  end

  it "takes each option of DSPy's own datasets, no more and no fewer" do
    dspys = Support.python_json(<<~PYTHON)
      import inspect, json
      from dspy.datasets import MATH, Colors, Dataset, HotPotQA
      kept = lambda p: p.kind not in (p.VAR_POSITIONAL, p.VAR_KEYWORD) and p.name != "self"
      classes = [Dataset, HotPotQA, Colors, MATH]
      print(json.dumps(sorted({p.name for c in classes for p in inspect.signature(c.__init__).parameters.values() if kept(p)})))
    PYTHON

    expect(DSPyRb::Wire::DSPyDataset.attribute_names.map(&:to_s).sort - ["name"]).to eq(dspys)
  end
end
