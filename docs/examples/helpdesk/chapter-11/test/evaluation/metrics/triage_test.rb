require "test_helper"

class Metrics::TriageTest < ActiveSupport::TestCase
  test "a ticket is triaged right only when its category and urgency both match" do
    example = DSPyRb::Example[
      subject: "Delete my account",
      body: "Please delete my account and everything you hold about me.",
      category: "account",
      urgent: false
    ]

    assert Metrics::Triage.call(example, DSPyRb::Prediction[category: "account", urgent: false])
    assert_not Metrics::Triage.call(example, DSPyRb::Prediction[category: "billing", urgent: false])
    assert_not Metrics::Triage.call(example, DSPyRb::Prediction[category: "account", urgent: true])
  end
end
