# frozen_string_literal: true

desc "Rewrite the parity harness's and the conformance cases' golden bodies for this DSPy version, after a bump"

task "parity:golden" do
  sh({ "PARITY_GOLDEN" => "write" }, "bundle", "exec", "rspec", "spec/parity", "spec/conformance")
end
