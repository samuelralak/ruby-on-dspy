# frozen_string_literal: true

require "open3"

RSpec.describe "The gem" do
  it "builds without a warning" do
    Dir.mktmpdir do |folder|
      gem = File.join(folder, "dspy-rb.gem")
      output, status = Open3.capture2e("gem", "build", "dspy-rb.gemspec", "--output", gem, chdir: Support::ROOT)

      expect(status).to be_success
      expect(output).not_to include("WARNING")
    end
  end
end
