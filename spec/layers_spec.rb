# frozen_string_literal: true

require "prism"

# The layer of each gem file, and the layers of the gem's constants it reads, found by the files defining them.
module Layers
  LIB = File.join(Support::ROOT, "lib", "dspy_rb")

  module_function

  # Each file of the layers given, with the layers it names beyond those allowed; the error tree, Secrets and the
  # version serve every layer, and name none.
  def stray(layers, allowed)
    Dir[File.join(LIB, "{#{layers.join(",")}}{.rb,/**/*.rb}")].filter_map do |file|
      beyond = named(file).uniq - allowed - [:shared]

      [file.delete_prefix("#{LIB}/"), beyond] if beyond.any?
    end
  end

  def layer(file)
    case file.delete_prefix("#{LIB}/")
    when %r{\A(wire|values|runtime|execution|setup)(/|\.rb\z)} then Regexp.last_match(1).to_sym
    when "errors.rb", "secrets.rb", "version.rb" then :shared
    else :api
    end
  end

  def named(file)
    references(Prism.parse_file(file).value, []).filter_map { |nesting, path| source(nesting, path) }.map { layer(_1) }
  end

  # Each constant read, with the lexical scopes it is read in; the name a class or module declares is no read.
  def references(node, nesting)
    case node
    when Prism::ModuleNode, Prism::ClassNode
      inner = [*nesting, [nesting.last, node.constant_path.slice].compact.join("::")]
      superclass = node.is_a?(Prism::ClassNode) && node.superclass

      [*(superclass ? references(superclass, nesting) : []), *(node.body ? references(node.body, inner) : [])]
    when Prism::ConstantReadNode, Prism::ConstantPathNode
      path = path(node)

      path ? [[nesting, path]] : []
    else node.compact_child_nodes.flat_map { references(_1, nesting) }
    end
  end

  # A constant's names from its first; nil when it hangs off something other than a constant (self.class::X).
  def path(node)
    return [node.name] if node.is_a?(Prism::ConstantReadNode) || node.parent.nil?

    head = node.parent.is_a?(Prism::ConstantReadNode) || node.parent.is_a?(Prism::ConstantPathNode)

    head && path(node.parent)&.push(node.name)
  end

  # The deepest gem file defining a name on the path, resolved as Ruby resolves it lexically; nil outside the gem.
  def source(nesting, path)
    scope = [*nesting.reverse.map { Object.const_get(_1) }, Object].find { _1.const_defined?(path.first, false) }
    found = nil

    path.each do |name|
      break unless scope.is_a?(Module) && scope.const_defined?(name, false)

      file = scope.const_source_location(name, false).first
      scope = scope.const_get(name, false)

      found = file if file&.start_with?(LIB)
    end

    found
  end
end

RSpec.describe Layers do
  it "keeps the shared files to themselves, wire/ and values/ at the bottom, and runtime/ from execution/" do
    expect(described_class.stray(%w[errors secrets version], %i[])).to eq([])
    expect(described_class.stray(%w[wire], %i[wire])).to eq([])
    expect(described_class.stray(%w[values], %i[values wire])).to eq([])
    expect(described_class.stray(%w[runtime], %i[runtime setup values wire api])).to eq([])
  end
end
