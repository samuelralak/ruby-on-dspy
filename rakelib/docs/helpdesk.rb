# frozen_string_literal: true

require "fileutils"
require "open3"
require "yaml"

module Docs
  # The Helpdesk app's files its chapter pages show, copied from the app's tags, each tag's commit recorded beside them.
  module Helpdesk
    ROOT = File.expand_path("../..", __dir__)
    COPIES = "docs/examples/helpdesk"

    # Each tag's commit and the paths a page shows from it; the paths are written by hand, the commits by `copy`.
    TAGS = "#{COPIES}/tags.yml".freeze

    HEADER = <<~YAML
      # The Helpdesk app's files each chapter page shows, copied from its tag by `bundle exec rake "docs:helpdesk[CHECKOUT]"`,
      # with the commit the tag named then. The app's own tests prove them.
    YAML

    module_function

    # Each listed file of `checkout` as its tag holds it, in a folder named for the tag, the folder's old copies gone.
    def copy(checkout, root: ROOT)
      tags = YAML.safe_load_file(File.join(root, TAGS))
      copied = tags.to_h { |tag, listed| [tag, tagged(checkout, root, tag, listed.fetch("paths"))] }

      File.write(File.join(root, TAGS), "#{HEADER}#{YAML.dump(copied).delete_prefix("---\n")}")
    end

    # One tag's files, copied into the folder named for it, and the tag's entry with its commit.
    def tagged(checkout, root, tag, paths)
      folder = File.join(root, COPIES, tag)

      FileUtils.rm_rf(folder)

      # The tag in full, so a branch of the same name is never read instead.
      ref = "refs/tags/#{tag}"

      paths.each { |path| write(File.join(folder, path), git(checkout, "show", "#{ref}:#{path}")) }

      { "commit" => git(checkout, "rev-parse", "#{ref}^{commit}").chomp, "paths" => paths }
    end

    def write(path, text)
      FileUtils.mkdir_p(File.dirname(path))
      File.write(path, text)
    end

    # What git writes to stdout; its warnings go to stderr, which a copy never takes.
    def git(checkout, *arguments)
      output, errors, status = Open3.capture3("git", "-C", checkout, *arguments)

      raise "git #{arguments.join(" ")} failed in #{checkout}: #{errors}" unless status.success?

      output
    end
  end
end
