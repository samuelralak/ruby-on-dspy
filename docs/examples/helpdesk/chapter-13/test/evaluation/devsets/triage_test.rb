require "test_helper"

class Devsets::TriageTest < ActiveSupport::TestCase
  test "each example gives triage only the ticket's subject and body" do
    Devsets::Triage.examples.each do |example|
      assert_equal [ :subject, :body ], example.inputs.keys
    end
  end

  test "each label's category is one triage can give" do
    (Devsets::Triage.examples + Testsets::Triage.examples).each do |example|
      assert_includes TriageTicket::CATEGORIES, example.category
    end
  end
end
