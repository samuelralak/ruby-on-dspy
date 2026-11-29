# frozen_string_literal: true

require "yaml"

module Conformance
  # Every Python example on DSPy's site, once, with its status: a case, a Ruby port, pending the additions it waits
  # for, or Python's alone, with the docs inventory's reasons verbatim.
  module Index
    FILE = File.join(__dir__, "index.yml")

    # The site's own examples, as the docs inventory scopes them: on a page of the navigation, live though out of it,
    # or in a notebook a page links.
    SCOPES = %w[nav live-not-in-nav linked-notebook].freeze

    HEADER = "# Generated from the docs inventory's examples.json by `bundle exec rake conformance:index[path]`:\n" \
             "# every Python example on DSPy #{DSPyRb::DSPY_VERSION}'s site, once, with its status.\n".freeze

    class << self
      def write(examples)
        listed = JSON.parse(File.read(examples)).select { _1["role"] == "example" && SCOPES.include?(_1["scope"]) }
        cases = CASES.to_set(&:example)

        File.write(FILE, HEADER + YAML.dump(listed.to_h { [_1["id"], status(_1, cases)] }).delete_prefix("---\n"))
      end

      def read
        YAML.safe_load_file(FILE)
      end

      private

      def status(example, cases)
        return { "status" => "case" } if cases.include?(example["id"])

        case example["gem_coverage"]
        when "runs-ruby-port" then { "status" => "ruby_port" }
        when "cannot" then { "status" => "python_only", "because" => example["cannot_run_because"] }
        else { "status" => "pending", "waits_for" => example["additions_required"] }
        end
      end
    end
  end
end
