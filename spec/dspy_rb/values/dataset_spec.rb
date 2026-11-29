# frozen_string_literal: true

RSpec.describe DSPyRb::Values::Dataset, "as a value" do
  let(:example) { DSPyRb::Example[color: "teal"] }

  let(:failure) { DSPyRb::Wire::Failure.new(ancestry: %w[AttributeError Exception], message: "no _test", retryable: false) }

  it "reads each split's Examples, frozen, and raises DSPy's own error for a split DSPy could not read" do
    dataset = described_class.new(splits: { train: [example], dev: [] }, failures: { test: failure })

    expect([dataset.train, dataset.dev]).to eq([[example], []])
    expect([dataset.splits, dataset.train, dataset.failures]).to all(be_frozen)
    expect { dataset.test }.to raise_error(DSPyRb::DSPyError, "AttributeError: no _test")
  end

  it "refuses a split of anything but Examples, by its place and class alone" do
    expect { described_class.new(splits: { train: [{ secret: 1 }] }, failures: {}) }
      .to raise_error(DSPyRb::Error, "examples come as an Array of DSPyRb::Example: item 0 is a Hash")

    expect { described_class.new(splits: [], failures: {}) }
      .to raise_error(DSPyRb::Error, "splits come as a Hash, not an Array")
  end
end
