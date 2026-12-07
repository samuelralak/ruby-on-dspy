require "test_helper"

class Trainsets::TriageTest < ActiveSupport::TestCase
  test "no ticket that tunes triage is one it's scored on" do
    training = Trainsets::Triage.examples.map(&:body)
    scoring = (Devsets::Triage.examples + Testsets::Triage.examples).map(&:body)

    assert_empty training & scoring
  end
end
