# frozen_string_literal: true

RSpec.describe DSPyRb::Values::Markers, "refusing text holding DSPy's custom-type markers" do
  it "refuses either marker, in a key, its to_s too, or deep in a History, by place alone, and takes any other text" do
    start, finish = described_class::TEXTS
    history = DSPyRb::Values::History[messages: [{ "body" => "#{start}[]#{finish}" }]]
    refused = "Ask#call's input holds DSPy's custom-type markers, which DSPy reserves for its own types: " \
              "remove the markers from the text"

    # A key the wire writes by its to_s, as a record named by its text would be.
    named = { Object.new.tap { |key| key.define_singleton_method(:to_s) { "#{start}[]" } } => 1 }

    [{ body: "#{start}[]" }, { body: "[]#{finish}" }, { "#{start}[]": 1 }, { history: }, { named: }].each do |marked|
      expect { described_class.refuse_marked(marked, "Ask#call's input") }.to raise_error(DSPyRb::Error, refused)
    end

    # Text in UTF-16 is left to Wire::Json, which refuses it plainly.
    taken = { body: "<<not a marker>>", utf16: start.encode("UTF-16LE") }

    expect(described_class.refuse_marked(taken, "Ask#call")).to equal(taken)
  end
end
