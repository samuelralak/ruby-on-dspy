# frozen_string_literal: true

desc "Write docs/snippets/examples/ from docs/examples/, a snippet for each example or each of its parts"

task "docs:snippets" do
  require_relative "docs/snippets"
  Docs::Snippets.write
end

desc "Copy the Helpdesk app's files the chapter pages show from its tags in CHECKOUT"

task "docs:helpdesk", [:checkout] do |_task, arguments|
  require_relative "docs/helpdesk"

  abort 'usage: bundle exec rake "docs:helpdesk[CHECKOUT]"' unless arguments[:checkout]

  Docs::Helpdesk.copy(arguments[:checkout])
end
