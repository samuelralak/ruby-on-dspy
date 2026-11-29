# frozen_string_literal: true

RSpec.describe "The run's caches" do
  it "keeps DSPy's disk cache, which each Python the run starts opens as it imports DSPy, out of the home folder" do
    cache = Support.python_json("import dspy, json; print(json.dumps(dspy.clients.DISK_CACHE_DIR))")

    expect(cache).to start_with(Dir.tmpdir)
    expect(cache).not_to start_with(Dir.home)
  end
end
