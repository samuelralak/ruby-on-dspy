module Trainsets::Triage
  def self.examples
    YAML.load_file(Rails.root.join("db/trainsets/triage.yml")).map do |ticket|
      DSPyRb::Example[
        subject: ticket["subject"],
        body: ticket["body"],
        category: ticket["category"],
        urgent: ticket["urgent"]
      ].with_inputs(:subject, :body)
    end
  end
end
