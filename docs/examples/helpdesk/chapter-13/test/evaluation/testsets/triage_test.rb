require "test_helper"

class Testsets::TriageTest < ActiveSupport::TestCase
  test "no test ticket is also in the devset" do
    test_bodies = Testsets::Triage.examples.map(&:body)
    devset_bodies = Devsets::Triage.examples.map(&:body)

    assert_empty test_bodies & devset_bodies
  end

  test "each label's category is one triage can give" do
    Testsets::Triage.examples.each do |example|
      assert_includes TriageTicket::CATEGORIES, example.category
    end
  end
end
