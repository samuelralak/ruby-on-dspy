# frozen_string_literal: true

require "pp"
require "yaml"

RSpec.describe DSPyRb::Values::Media do
  let(:base64) { "A" * 96 }

  it "shows each of DSPy's media types as DSPy's repr, its base64 by length alone, however it is printed" do
    values = [
      DSPyRb::Values::Image.new(url: "data:image/png;base64,#{base64}"),
      DSPyRb::Values::Audio.new(data: base64, audio_format: "wav"),
      DSPyRb::Values::Attachment.new(file_data: "data:application/pdf;base64,#{base64}", filename: "a.pdf")
    ]
    shown = [
      "Image(url=data:image/png;base64,<IMAGE_BASE_64_ENCODED(96)>)",
      "Audio(data=<AUDIO_BASE_64_ENCODED(96)>, audio_format='wav')",
      "File(file_data=<DATA_URI(application/pdf, 96 chars)>, filename='a.pdf')"
    ]

    expect(values.map(&:inspect)).to eq(shown)
    expect(values.map(&:pretty_inspect)).to eq(shown.map { "#{_1}\n" })
  end

  it "shows a URL whole, as DSPy does, key-like text hidden, and refuses a field DSPy's type has not" do
    expect(DSPyRb::Values::Image.new(url: "https://example.com/a.png?k=sk-abc12345").inspect)
      .to eq("Image(url='https://example.com/a.png?k=[hidden]')")

    expect { DSPyRb::Values::Image.new(url: "https://example.com/a.png", detail: "high") }
      .to raise_error(Dry::Struct::Error)
  end

  it "goes to YAML plain, as JSON carries it, so YAML.safe_load reads it back" do
    photo = DSPyRb::Values::Image.new(url: "https://example.com/a.png")

    expect(YAML.safe_load(YAML.dump(photo))).to eq("url" => photo.url)
  end
end

RSpec.describe DSPyRb::Values::Media, "through Marshal" do
  it "comes back whole, frozen as the crossing holds it, with no hash another process would miss" do
    values = [
      DSPyRb::Values::Image.new(url: "https://example.com/a.png"),
      DSPyRb::Values::Audio.new(data: "AAAA", audio_format: "wav"),
      DSPyRb::Values::Attachment.new(file_id: "file-1")
    ].map(&:freeze)
    loaded = values.map { Marshal.load(Marshal.dump(_1)) }

    expect(loaded).to eq(values)
    expect(loaded.map(&:instance_variables)).to all(eq([:@attributes]))
  end
end
