# frozen_string_literal: true

require "fileutils"
require "yaml"
require_relative "parts"

module Docs
  # The snippets written from docs/examples/ and what each prints, beside the pages that show them.
  module Snippets
    ROOT = File.expand_path("../..", __dir__)
    EXAMPLES = "docs/examples"
    FIXTURES = "spec/fixtures/docs/examples"
    WRITTEN = "docs/snippets/examples"

    # The Helpdesk app's files as the copy task leaves them, one folder a tag, shown whole and never run here.
    HELPDESK = "#{EXAMPLES}/helpdesk".freeze

    # A page's import of a written snippet: the name it takes, and the snippet's path from the site's root.
    IMPORT = %r{^import\s+(\w+)\s+from\s+["'](/snippets/examples/[^"']+)["']}

    # An MDX comment, which shows nothing.
    COMMENT = %r{\{/\*.*?\*/\}}m

    module_function

    # Every snippet's path and MDX: the examples', then the Helpdesk copies'.
    def files
      examples.merge(copies)
    end

    # Each snippet's path and MDX: a/b.rb gives a/b.mdx or b.<part>.mdx, and b.output.mdx for what it prints.
    def examples
      run.each_with_object({}) do |example, files|
        base = example.sub(EXAMPLES, WRITTEN).delete_suffix(".rb")
        parts = Parts.of(source(example), example)
        printed = output(example)

        parts.each { |name, mdx| files["#{[base, name].compact.join(".")}.mdx"] = mdx }

        files["#{base}.output.mdx"] = printed if printed
      end
    end

    # The examples ruby-on-dspy runs: every Ruby file under docs/examples/ but the Helpdesk app's.
    def run
      Dir.glob("#{EXAMPLES}/**/*.rb", base: ROOT).reject { _1.start_with?("#{HELPDESK}/") }
    end

    # Each Helpdesk copy's snippet, titled by its app path: chapter-1/app/a.rb gives chapter-1/app/a.rb.mdx.
    def copies
      Dir.glob("#{HELPDESK}/*/**/*", base: ROOT).select { File.file?(File.join(ROOT, _1)) }.to_h do |copy|
        path = copy.delete_prefix("#{HELPDESK}/").split("/", 2).last

        ["#{copy.sub(EXAMPLES, WRITTEN)}.mdx", Parts.whole(File.read(File.join(ROOT, copy)), copy, path)]
      end
    end

    # What an example prints, from its fixture; nil when it prints nothing, or has no fixture for the runner to refuse.
    def output(example)
      fixture = example.sub(EXAMPLES, FIXTURES).sub(/\.rb\z/, ".yml")
      full = File.join(ROOT, fixture)
      prints = File.exist?(full) ? YAML.safe_load_file(full).fetch("prints") : ""

      Parts.output(prints, fixture) unless prints.empty?
    end

    def write
      written = files

      (on_disk - written.keys).each { File.delete(File.join(ROOT, _1)) }

      written.each do |path, mdx|
        FileUtils.mkdir_p(File.join(ROOT, File.dirname(path)))
        File.write(File.join(ROOT, path), mdx)
      end
    end

    def stale
      files.reject { |path, mdx| current(path) == mdx }.keys
    end

    def orphaned
      on_disk - files.keys
    end

    # Each part an example leaves out as unchanged that no other example shows word for word, by its first line.
    def unmatched
      shown = run.to_h { [_1, Parts.shown(source(_1))] }

      run.flat_map do |example|
        others = shown.except(example).values
        unseen = Parts.unchanged(source(example)).reject { |code| others.any? { _1.include?(code) } }

        unseen.map { "#{example}: #{_1[/\S.*/]}" }
      end
    end

    # Snippets a page imports that are not there.
    def missing
      imports.map(&:first).uniq - on_disk
    end

    # Snippets no page shows: imported, and rendered by that name outside a comment.
    def unshown
      on_disk - imports.select(&:last).map(&:first)
    end

    def on_disk
      Dir.glob("#{WRITTEN}/**/*.mdx", base: ROOT)
    end

    # Each page's import of a written snippet, as the snippet's path and whether the page renders the name it takes.
    def imports
      pages = Dir.glob("docs/**/*.mdx", base: ROOT).reject { _1.start_with?("docs/snippets/") }

      pages.flat_map do |page|
        text = File.read(File.join(ROOT, page)).gsub(COMMENT, "")

        text.scan(IMPORT).map { |name, path| ["docs#{path}", text.match?(%r{<#{name}[\s/>]})] }
      end
    end

    # An example's code, as its file holds it.
    def source(example)
      File.read(File.join(ROOT, example))
    end

    # A written file's text, nil when it is not there.
    def current(path)
      full = File.join(ROOT, path)

      File.read(full) if File.exist?(full)
    end
  end
end
