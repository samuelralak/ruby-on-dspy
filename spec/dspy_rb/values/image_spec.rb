# frozen_string_literal: true

RSpec.describe DSPyRb::Values::Image do
  let(:png) { File.binread(File.join(Support::ROOT, "spec", "fixtures", "media", "photo.png")) }

  it "gives the bytes and media type DSPy's to_pil reads from its data URI, line breaks dropped as DSPy drops them" do
    image = described_class.new(url: "data:image/png;base64,#{[png].pack("m")}")

    expect([image.to_blob, image.to_blob.encoding, image.media_type]).to eq([png, Encoding::BINARY, "image/png"])
  end

  it "refuses a URL, a malformed data URI, and base64 DSPy cannot read either, with DSPy's messages" do
    expect { described_class.new(url: "https://example.com/a.png").to_blob }.to raise_error(
      DSPyRb::Error,
      "DSPyRb::Types::Image needs an embedded base64 image, not a URL: https://example.com/a.png"
    )

    expect { described_class.new(url: "data:image/png,iVBO").media_type }
      .to raise_error(DSPyRb::Error, "A data URI must look like data:<media-type>;base64,<payload>")

    expect { described_class.new(url: "data:image/png;base64,iVB").to_blob }
      .to raise_error(DSPyRb::Error, "DSPyRb::Types::Image#to_blob needs whole base64: this image's is malformed")
  end
end
