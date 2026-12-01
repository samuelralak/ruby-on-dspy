# frozen_string_literal: true

module DSPyRb
  # A Module's Ruby source, as MIPROv2's proposer reads a Python one's (dspy/propose/utils.py:146-188).
  module Source
    # A key by its provider's prefix, holding a digit, so words such as key-value stay.
    KEY = /(?i)\b(?:(?:sk|key)[-_]|aiza)(?=[A-Za-z0-9_\-*.]*\d)[A-Za-z0-9_\-*.]{4,}/

    # Its signatures and sub-modules, then its own class, joined as DSPy joins them; none where its own can't be read.
    def self.text(program)
      own = read(program.class)
      header = (classes(program).uniq - [program.class]).filter_map { read(_1) }

      "#{header.join("\n\n")}\n\n#{own}" if own
    end

    # Each part's signature, or a sub-module's classes, its parts' before its own, as DSPy recurses.
    def self.classes(program)
      held = Parts.new(program).to_enum(:walk).filter_map { |path, part| part unless path.include?(".") }

      held.flat_map { _1.is_a?(Module) ? [*classes(_1), _1.class] : [_1.instance_variable_get(:@signature)] }
    end

    # A class as its file defines it, in UTF-8, its keys hidden; none for one made by Class.new, or whose file is gone.
    def self.read(klass)
      file, line = klass&.name && Object.const_source_location(klass.name)

      return unless file && File.file?(file)

      found = nodes(Prism.parse_file(file).value).find { defines?(_1, klass, line) }

      hidden(found.slice.encode(Encoding::UTF_8, invalid: :replace, undef: :replace)) if found
    end

    def self.defines?(node, klass, line)
      node.is_a?(Prism::ClassNode) && node.location.start_line == line && node.name.to_s == klass.name.split("::").last
    end

    # A class's text, each string and comment in it hidden as `hide` hides it, the last first so offsets hold.
    def self.hidden(text)
      parsed = Prism.parse(text)
      spots = nodes(parsed.value).grep(Prism::StringNode).map(&:content_loc) + parsed.comments.map(&:location)

      spots.sort_by { -_1.start_offset }.each_with_object(text.dup) { |spot, shown| hide(spot, text, shown) }
    end

    # A string after a name that may hold a key, as in `api_key = "..."`, hidden whole; else its prefixed keys alone.
    def self.hide(spot, text, shown)
      named = text.byteslice([spot.start_offset - 64, 0].max...spot.start_offset).scrub[/([\w-]+)\W*\z/, 1].to_s
      kept = Secrets::NAME.match?(named) ? Secrets::HIDDEN : spot.slice.gsub(KEY, Secrets::HIDDEN)

      shown.bytesplice(spot.start_offset, spot.length, kept)
    end

    # A node and each node under it, in the order they're written.
    def self.nodes(node)
      [node, *node.compact_child_nodes.flat_map { nodes(_1) }]
    end

    private_class_method :classes, :read, :defines?, :hidden, :hide, :nodes
  end

  private_constant :Source
end
