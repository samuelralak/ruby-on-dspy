# frozen_string_literal: true

require_relative "../support/docs/active_job"

RSpec.shared_context "with a job whose callbacks note what they see" do
  let(:log) { [] }

  # A base class's callback noting the job it runs with, and a job's own callback returning a value of its own.
  let(:job) do
    noted = log

    base = Class.new(Docs::ActiveJob::Base) do
      around_perform do |job, perform|
        noted << [:base, equal?(job)]
        perform.call
      end
    end

    Class.new(base) do
      around_perform do |_job, perform|
        noted << :own
        perform.call
        "the callback's own value"
      end

      define_method(:perform) { |text| text.upcase }
    end
  end
end

RSpec.describe Docs::ActiveJob::Base do
  include_context "with a job whose callbacks note what they see"

  it "runs perform inside every around callback, the base class's first, with the job as self" do
    job.perform_now("paris")

    expect(log).to eq([[:base, true], :own])
  end

  it "gives what perform gives, whatever a callback returns" do
    expect(job.perform_now("paris")).to eq("PARIS")
  end

  it "ends a job whose error it discards, giving the error, and raises any other" do
    discarding = Class.new(job) { discard_on ArgumentError }
    failing = ->(error) { Class.new(discarding) { define_method(:perform) { |_text| raise error } } }

    expect(failing.call(ArgumentError.new("refused")).perform_now("paris")).to be_a(ArgumentError)
    expect { failing.call(IOError.new("lost")).perform_now("paris") }.to raise_error(IOError)
  end
end
