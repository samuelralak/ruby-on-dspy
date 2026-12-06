# frozen_string_literal: true

RSpec.describe DSPyRb::Audio, :one_python do
  it "is made from bytes and their format, the bytes sent as they are, as Types::Audio" do
    clip = File.binread(File.join(Support::ROOT, "spec", "fixtures", "media", "clip.wav"))

    expect(described_class[clip, audio_format: "wav"])
      .to be_a(described_class).and(have_attributes(data: [clip].pack("m0")))
  end

  it "leaves DSPy to refuse data beside samples, and a rate of no positive Integer, as the value is made" do
    expect { described_class[[0.1], data: "UklGRg=="] }
      .to raise_error(DSPyRb::DSPyError, /\ATypeError: Audio received data as both a positional and keyword argument/)

    expect { described_class.from_array([0.1], sampling_rate: 8000.0) }.to raise_error(DSPyRb::DSPyError, /\ATypeError/)
  end

  it "packs Integers in the byte order numpy reads, as parity's little-endian String gives them" do
    { "int16" => "s<*", "int32" => "l<*" }.each do |dtype, directive|
      expect(described_class.from_array([1000, -1000], sampling_rate: 8000, dtype:))
        .to eq(described_class.from_array([1000, -1000].pack(directive), sampling_rate: 8000, dtype:))
    end
  end
end

RSpec.describe DSPyRb::Audio, "downloaded", :one_python do
  it "passes DSPy's from_url its timeout, and refuses DSPy's markers a server's Content-Type gives, as in an input" do
    marked = "wav<<CUSTOM-TYPE-START-IDENTIFIER>>[]<<CUSTOM-TYPE-END-IDENTIFIER>>"

    Support::Served.at("RIFF", "audio/#{marked}") do |url|
      expect { described_class.from_url(url, timeout: 5) }
        .to raise_error(DSPyRb::Error, /\ADSPyRb::Audio\.from_url's value holds DSPy's custom-type markers/)

      expect { described_class.from_url(url, timeout: 0) }
        .to raise_error(DSPyRb::DSPyError, /\AValueError: Attempted to set connect timeout to 0/)
    end

    expect { DSPyRb::Predict["clip -> answer"].call(clip: DSPyRb::Values::Audio.new(data: "", audio_format: marked)) }
      .to raise_error(DSPyRb::Error, /\ADSPyRb::Predict#call's input holds DSPy's custom-type markers/)
  end
end

RSpec.describe DSPyRb::Audio, "given samples numpy cannot read", :one_python do
  it "leaves a packed String's whole frames to numpy, which refuses part of one as the value is made" do
    expect { described_class.from_array(("\x00" * 6).b, sampling_rate: 8000, dtype: "int16", channels: 2) }
      .to raise_error(DSPyRb::DSPyError, /\AValueError: cannot reshape array of size 3 into shape \(2\)/)
  end
end

RSpec.describe DSPyRb::Audio, "given samples it cannot take as given" do
  it "refuses samples packing would change or misread, and a rate or dtype with no samples, before any Python" do
    {
      [[1000, -1000], {}] => "takes Integer samples with dtype: \"int16\" or \"int32\"",
      [[0.5], { dtype: "int16" }] => "takes int16 samples as Integers it holds",
      [[40_000], { dtype: "int16" }] => "takes int16 samples as Integers it holds",
      [[[0.1, 0.2], [0.3]], {}] => "takes frames as Arrays of one width, at least 1",
      [["0.5"], {}] => "takes samples as Integers and Floats",
      ["\x00\x00", { dtype: "int16" }] => "takes samples as an Array, or packed in a binary String",
      ["\x00\x00".b, {}] => "needs dtype",
      [[0.1], { channels: 2 }] => "takes channels for a packed String alone: an Array's frames give its own"
    }.each do |(samples, options), refusal|
      expect { described_class.from_array(samples, sampling_rate: 8000, **options) }
        .to raise_error(DSPyRb::Error, "DSPyRb::Audio.from_array #{refusal}")
    end

    refusal = "DSPyRb::Audio[] takes sampling_rate and dtype for samples as an Array alone"

    expect { described_class["data:audio/wav;base64,UklGRg==", dtype: "int16"] }.to raise_error(DSPyRb::Error, refusal)

    expect { described_class[data: "UklGRg==", audio_format: "wav", sampling_rate: 8000] }
      .to raise_error(DSPyRb::Error, refusal)
  end
end
