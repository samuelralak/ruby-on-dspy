require "test_helper"

class Testsets::TriageTest < ActiveSupport::TestCase
  test "no test ticket is one triage is scored on in the devset" do
    testing = Testsets::Triage.examples.map(&:body)
    scoring = Devsets::Triage.examples.map(&:body)

    assert_empty testing & scoring
  end
end
