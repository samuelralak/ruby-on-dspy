# frozen_string_literal: true

RSpec.describe DSPyRb::Values do
  let(:homes) { %w[values wire].map { File.join(Support::ROOT, "lib", "dspy_rb", _1, "") } }

  it "holds every struct the gem defines, beside the wire's messages" do
    structs = ObjectSpace.each_object(Class).select { _1 < Dry::Struct && _1.name&.start_with?("DSPyRb::") }
    stray = structs.reject { Object.const_source_location(_1.name).first.start_with?(*homes) }

    expect(structs.map(&:name)).to include("DSPyRb::Values::Prediction", "DSPyRb::Wire::Completed")
    expect(stray.map(&:name)).to eq([])
  end

  it "holds every named type the gem defines, beside the wire's, and none in a program's file" do
    named = constants(DSPyRb).select { |owner, name| type?(owner.const_get(name, false)) }
    stray = named.reject { |owner, name| owner.const_source_location(name, false).first.start_with?(*homes) }

    expect(named.map { _1.join("::") }).to include("DSPyRb::Values::Types::Examples", "DSPyRb::Wire::Types::Id")
    expect(stray.map { _1.join("::") }).to eq([])
  end

  # A type that is no struct, whose own class the first example places.
  def type?(value) = value.is_a?(Dry::Types::Type) && !value.is_a?(Module)

  # Each constant under the gem's modules, as its owner and name, the modules' own included.
  def constants(owner, seen = [])
    return [] if seen.include?(owner)

    seen << owner

    owner.constants(false).flat_map do |name|
      value = owner.const_get(name, false)
      inner = value.is_a?(Module) && value.name&.start_with?("DSPyRb::") ? constants(value, seen) : []

      [[owner, name], *inner]
    end
  end
end
