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
end
