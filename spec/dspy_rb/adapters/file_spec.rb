# frozen_string_literal: true

RSpec.describe DSPyRb::Types::File, :one_python do
  let(:paper) { File.join(Support::ROOT, "spec", "fixtures", "media", "paper.pdf") }

  it "leaves out a keyword given nil, so DSPy's own default holds, and leaves Ruby's File unshadowed" do
    expect(described_class.from_bytes(File.binread(paper), mime_type: nil).file_data)
      .to start_with("data:application/octet-stream;base64,")

    expect(described_class.from_path(paper)).to be_a(described_class).and(have_attributes(filename: "paper.pdf"))
    expect(described_class.from_file_id("file-1").inspect).to eq("File(file_id='file-1')")
    expect(DSPyRb.const_defined?(:File, false)).to be(false)
  end
end
