# frozen_string_literal: true

RSpec.describe DSPyRb.const_get(:Parts), "rebinding a frozen program" do
  include Support::Programs

  it "refuses a frozen module it would change before any write, and rebinds past one it would not" do
    top = Support::Programs::Holding.new(Support::Programs::Inner.new, *Array.new(2) { DSPyRb::Predict["q -> a"] })
    held = nested_program
    first = held.instance_variable_get(:@first)
    programs = [top.freeze, held.tap { _1.instance_variable_get(:@inner).freeze }]

    programs.each do |program|
      before = parts_of(program).names.keys

      expect { parts_of(program).rebind(before.to_h { [_1, _1.dup] }.compare_by_identity) }
        .to raise_error(DSPyRb::Error, /\A#{program.class}#load loads in place, and cannot change a frozen /)

      expect(parts_of(program).names.keys).to eq(before)
    end

    expect(parts_of(held).rebind({ first => first.dup }.compare_by_identity).instance_variable_get(:@again))
      .not_to equal(first)
  end
end
