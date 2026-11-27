# frozen_string_literal: true

RSpec.describe DSPyRb::Values do
  it "holds every struct the gem defines, beside the wire's messages" do
    structs = ObjectSpace.each_object(Class).select { _1 < Dry::Struct && _1.name&.start_with?("DSPyRb::") }
    homes = %w[values wire].map { File.join(Support::ROOT, "lib", "dspy_rb", _1, "") }
    stray = structs.reject { Object.const_source_location(_1.name).first.start_with?(*homes) }

    expect(structs.map(&:name)).to include("DSPyRb::Values::Prediction", "DSPyRb::Wire::Completed")
    expect(stray.map(&:name)).to eq([])
  end
end
