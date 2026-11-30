ENV["RAILS_ENV"] ||= "test"
require_relative "../config/environment"
require "rails/test_help"

# No real model in tests: each model call runs on a DSPyRb::DummyLM given by DSPyRb.context.
DSPyRb.configure do |config|
  config.lm = nil
end

module ActiveSupport
  class TestCase
    # Run tests in parallel with specified workers
    parallelize(workers: :number_of_processors)

    # Setup all fixtures in test/fixtures/*.yml for all tests in alphabetical order.
    fixtures :all

    # Add more helper methods to be used by all tests here...
    def scripted_model(answers = "ticket_answers.yml")
      DSPyRb::DummyLM[YAML.load_file(file_fixture(answers))]
    end
  end
end
