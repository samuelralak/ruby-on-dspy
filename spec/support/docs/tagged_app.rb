# frozen_string_literal: true

require "open3"

module Docs
  # A throwaway git repo standing in for the Helpdesk app: files committed and tagged, as its chapters are.
  class TaggedApp
    extend Dry::Initializer

    # Git as a fresh machine has it: no user settings, and nothing signed.
    ISOLATED = { "GIT_CONFIG_GLOBAL" => File::NULL, "GIT_CONFIG_NOSYSTEM" => "1" }.freeze
    AUTHOR = %w[-c user.name=t -c user.email=t@t].freeze

    param :folder, DSPyRb::Wire::Types::Strict::String

    # An empty repo in `folder`.
    def self.made(folder)
      FileUtils.mkdir_p(folder)

      new(folder).tap { _1.git("init", "--quiet") }
    end

    # A commit of `files`, by path, tagged `name`.
    def tag(name, files)
      files.each do |path, text|
        FileUtils.mkdir_p(File.join(folder, File.dirname(path)))
        File.write(File.join(folder, path), text)
      end

      git("add", "--all")
      git("commit", "--quiet", "--message", name)
      git("tag", name)
    end

    def commit(tag)
      git("rev-parse", tag)
    end

    def git(*)
      output, status = Open3.capture2e(ISOLATED, "git", "-C", folder, *AUTHOR, *)

      raise output unless status.success?

      output.chomp
    end
  end
end
