# frozen_string_literal: true

RSpec.describe DSPyRb::Error do
  it "is the base of every error the gem raises, itself a StandardError" do
    errors = [DSPyRb::SetupError, DSPyRb::Refused, DSPyRb::Unavailable, DSPyRb::Stopped, DSPyRb::DSPyError, DSPyRb::Wire::Invalid]

    expect(errors).to all(be < described_class)
    expect(described_class).to be < StandardError
  end

  describe DSPyRb::Stopped do
    it "carries the host's class and attributes, and the calls made before it, frozen" do
      stop = DSPyRb::Wire::Stop.new(python_class: "pilot.Cap", attributes: { code: 75 })
      error = described_class.new(stop, [])

      expect(
        [
          error.python_class,
          error.attributes,
          error.message
        ]
      ).to eq(["pilot.Cap", { code: 75 }, "stopped by the host: pilot.Cap"])
      expect(error.calls).to be_frozen
    end
  end
end
