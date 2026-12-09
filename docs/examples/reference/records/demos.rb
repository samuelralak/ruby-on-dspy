# frozen_string_literal: true

require "tmpdir"

ana = DSPyRb::Example[
  message: "Hi, Ana Lima here. Please reply to ana@example.com.",
  contact: Contact.new(name: "Ana Lima", email: "ana@example.com")
]
extract = DSPyRb::Predict[ExtractContact, demos: [ana]]

Dir.mktmpdir do |folder|
  path = File.join(folder, "extract.json")

  extract.save(path)
  p JSON.parse(File.read(path))["demos"].first["contact"]

  loaded = DSPyRb::Predict[ExtractContact].load(path)

  p loaded.demos.first.contact
end
