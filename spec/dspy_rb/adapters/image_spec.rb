# frozen_string_literal: true

RSpec.describe DSPyRb::Image, :one_python do
  let(:photo) { File.join(Support::ROOT, "spec", "fixtures", "media", "photo.png") }

  it "is made in Python by DSPy's own constructor, from a Pathname too, a frozen Types::Image" do
    image = described_class.from_path(Pathname("spec/fixtures/media/photo.png"))

    expect(image.url).to eq("data:image/png;base64,#{[File.binread(photo)].pack("m0")}")
    expect([image, image.url]).to all(be_frozen)
    expect(image).to be_a(DSPyRb::Types::Image)
  end

  it "raises DSPy's own error as it is made, and refuses text that is no UTF-8 by its call" do
    expect { described_class.from_path("missing.png") }
      .to raise_error(DSPyRb::DSPyError, /\AValueError: File not found: /)

    expect { described_class[File.read(photo)] }.to raise_error(
      DSPyRb::Error,
      "DSPyRb::Image[] takes text in UTF-8, or bytes as a binary String, as File.binread gives them"
    )
  end
end

RSpec.describe DSPyRb::Image, "downloaded", :one_python do
  it "downloads by DSPy's from_url, the server's Content-Type naming the data, each keyword given passed to DSPy" do
    photo = File.binread(File.join(Support::ROOT, "spec", "fixtures", "media", "photo.png"))

    Support::Served.at(photo, "image/png") do |url|
      expect(described_class.from_url(url, verify: false, timeout: 5).url)
        .to eq("data:image/png;base64,#{[photo].pack("m0")}")

      expect { described_class.from_url(url, timeout: 0) }
        .to raise_error(DSPyRb::DSPyError, /\AValueError: Attempted to set connect timeout to 0/)
    end
  end
end
