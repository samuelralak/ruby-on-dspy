# frozen_string_literal: true

require_relative "../support/docs/output"

RSpec.describe Docs::Output do
  it "masks the time and process id a Logger line starts with, which change on every run" do
    line = "I, [2026-12-01T14:08:43.511775 #30319]  INFO -- : sent\n"

    expect(described_class.masked(line)).to eq("I, [time #pid]  INFO -- : sent\n")
  end

  it "leaves every other line as it is" do
    expect(described_class.masked("[2026-12-01] #1 sent\n")).to eq("[2026-12-01] #1 sent\n")
  end
end
