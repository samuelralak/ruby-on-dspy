# frozen_string_literal: true

desc "Write docs/snippets/examples/ from docs/examples/, a snippet for each example or each of its parts"

task "docs:snippets" do
  require_relative "docs/snippets"
  Docs::Snippets.write
end
