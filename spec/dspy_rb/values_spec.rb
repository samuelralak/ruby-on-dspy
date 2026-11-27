# frozen_string_literal: true

RSpec.describe DSPyRb::Values do
  # The public programs that take options: strict structs, but programs, not data.
  let(:programs) { %w[DSPyRb::Predict DSPyRb::ChainOfThought] }

  it "holds every struct the gem defines, beside the wire's messages and the public programs" do
    structs = ObjectSpace.each_object(Class).select { _1 < Dry::Struct && _1.name&.start_with?("DSPyRb::") }
    homes = %w[values wire].map { File.join(Support::ROOT, "lib", "dspy_rb", _1, "") }

    stray = structs.reject do |struct|
      programs.include?(struct.name) || Object.const_source_location(struct.name).first.start_with?(*homes)
    end

    expect(structs.map(&:name)).to include("DSPyRb::Values::Prediction", "DSPyRb::Wire::Completed")
    expect(stray.map(&:name)).to eq([])
  end
end
