# frozen_string_literal: true

RSpec.describe DSPyRb.const_get(:Parts), "rebinding a frozen program" do
  include Support::Programs

  def rebound(program)
    parts = parts_of(program)

    parts.rebind(parts.names.keys.to_h { [_1, _1.dup] }.compare_by_identity)
  end

  it "refuses a frozen program before it rebinds a module the program holds first" do
    inner = Support::Programs::Inner.new
    answer = inner.instance_variable_get(:@answer)
    program = Support::Programs::Holding.new(inner, *Array.new(2) { DSPyRb::Predict["question -> answer"] }).freeze

    expect { rebound(program) }.to raise_error(
      DSPyRb::Error,
      "#{program.class}#load loads in place, and cannot change a frozen #{program.class}"
    )

    expect(inner.instance_variable_get(:@answer)).to equal(answer)
  end

  it "refuses a frozen module it holds before it rebinds the program's own predictor" do
    program = nested_program
    first = program.instance_variable_get(:@first)

    program.instance_variable_get(:@inner).freeze

    expect { rebound(program) }.to raise_error(
      DSPyRb::Error,
      "#{program.class}#load loads in place, and cannot change a frozen #{Support::Programs::Inner}"
    )

    expect(program.instance_variable_get(:@first)).to equal(first)
  end
end
