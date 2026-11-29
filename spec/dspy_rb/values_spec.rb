# frozen_string_literal: true

RSpec.describe DSPyRb::Values, "as the home of structs" do
  let(:structs) { ObjectSpace.each_object(Class).select { _1 < Dry::Struct && _1.name&.start_with?("DSPyRb::") } }

  # Each module or class of the gem's giving `struct` a method written outside the value homes, by a mix or a
  # reopening.
  def mixed(struct)
    found = [struct, struct.singleton_class].flat_map { |holder| methods_of(holder) }

    found.select { stray?(_1.source_location&.first) }.map { _1.owner.inspect }.uniq
  end

  # Every method an instance of `holder` has, its private ones included.
  def methods_of(holder)
    (holder.instance_methods + holder.private_instance_methods).map { holder.instance_method(_1) }
  end

  # A file of the gem's, lib/dspy_rb.rb or one under lib/dspy_rb/, outside the value homes.
  def stray?(file)
    file&.start_with?(File.join(Support::ROOT, "lib", "dspy_rb")) && !file.start_with?(*Support.value_homes)
  end

  it "holds every struct the gem defines, beside the wire's messages" do
    stray = structs.reject { Object.const_source_location(_1.name).first.start_with?(*Support.value_homes) }

    expect(structs.map(&:name)).to include("DSPyRb::Values::Prediction", "DSPyRb::Wire::Completed")
    expect(stray.map(&:name)).to eq([])
  end

  it "mixes no behaviour into a struct: none has a method the gem writes beyond its homes, mixed in or reopened" do
    mixes = structs.to_h { [_1.name, mixed(_1)] }.reject { |_, owners| owners.empty? }

    expect(mixes).to eq({})
  end
end

RSpec.describe DSPyRb::Values, "as the home of named types" do
  it "holds every named type the gem defines, beside the wire's, and none in a program's file" do
    named = constants(DSPyRb).select { |owner, name| type?(owner.const_get(name, false)) }
    homes = Support.value_homes
    stray = named.reject { |owner, name| owner.const_source_location(name, false).first.start_with?(*homes) }

    expect(named.map { _1.join("::") }).to include("DSPyRb::Values::Types::Examples", "DSPyRb::Wire::Types::Id")
    expect(stray.map { _1.join("::") }).to eq([])
  end

  # A dry type that is no struct, as a struct is a class, or a Proc, which a param takes as a type too.
  def type?(value)
    value.is_a?(Proc) || (value.is_a?(Dry::Types::Type) && !value.is_a?(Module))
  end

  # Read by Module's own name, which a module may hide with a method of its own.
  def gem?(value)
    value.is_a?(Module) && Module.instance_method(:name).bind_call(value)&.start_with?("DSPyRb::")
  end

  # Each constant under the gem's modules, as its owner and name, the modules' own included.
  def constants(owner, seen = [])
    return [] if seen.include?(owner)

    seen << owner

    owner.constants(false).flat_map do |name|
      value = owner.const_get(name, false)
      inner = gem?(value) ? constants(value, seen) : []

      [[owner, name], *inner]
    end
  end
end

RSpec.describe DSPyRb::Values, "Example and Prediction" do
  # Whether nothing reachable from `value` can be changed in place.
  def frozen_through?(value)
    value.frozen? && case value
                     when Hash then value.all? { |key, item| frozen_through?(key) && frozen_through?(item) }
                     when Array then value.all? { frozen_through?(_1) }
                     else true
                     end
  end

  it "are frozen through, so nothing to_h, values or a reader gives changes them, and the caller's own stay as given" do
    given = +"What is 2+2?"
    example = DSPyRb::Example[question: given, tags: [+"math"]].with_inputs(:question)
    prediction = DSPyRb::Prediction[answer: +"4", steps: [{ said: +"two and two" }]]
    readers = [example.to_h, example[:tags], example.input_keys, example.inputs.to_h, example.labels.to_h]
    readers += [prediction.to_h, prediction.values, prediction.steps, prediction.spend.calls]

    expect(readers + example.values + example.keys).to all(satisfy { frozen_through?(_1) })
    expect { example.to_h[:question] = "?" }.to raise_error(FrozenError)
    expect { prediction.to_h[:answer] << "!" }.to raise_error(FrozenError)
    expect(given.frozen?).to be(false)
  end
end
