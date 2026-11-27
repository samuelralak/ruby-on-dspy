# frozen_string_literal: true

desc "Rewrite the parity harness's golden bodies for this DSPy version, after a bump"

task "parity:golden" do
  sh({ "PARITY_GOLDEN" => "write" }, "bundle", "exec", "rspec", "spec/parity")
end
