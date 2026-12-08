# frozen_string_literal: true

require_relative "../../../rakelib/wire/manifest"

RSpec.describe DSPyRb::Wire::PythonViews do
  it "renders each shape as a frozen dataclass, its omittable keys None and its kind fixed" do
    expect(described_class.render(DSPyRb::Wire::Manifest.to_h)).to include(<<~PYTHON)
      @dataclass(frozen=True, kw_only=True, slots=True)
      class Refused:
          """The wire's Refused, as its struct in DSPyRb::Wire defines it."""

          id: int | None = None
          kind: Literal["refused"] = "refused"
          reason: str
    PYTHON
  end

  it "renders a string constant too long for a line in parts within parentheses, a line each, as ruff leaves it" do
    rendered = described_class.render(DSPyRb::Wire::Manifest.to_h.merge("cut_at" => "#{"a" * 100}#{"b" * 10}"))

    expect(rendered).to include(%(CUT_AT: Final = (\n    "#{"a" * 100}"\n    "#{"b" * 10}"\n)\n))
  end
end
