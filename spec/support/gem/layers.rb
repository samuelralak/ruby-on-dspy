# frozen_string_literal: true

require "prism"

# The layer of each gem file, and the layers of the gem's constants it reads, found by the files defining them.
module Layers
  LIB = File.join(Support::ROOT, "lib", "dspy_rb")
  LAYERS = %w[wire values setup runtime execution].freeze
  SHARED = %w[errors secrets version].freeze

  # The API's folders, named for DSPy's packages; their files' names are flat in DSPyRb, as DSPy exports them.
  API = %w[predict teleprompt clients evaluate datasets signatures primitives adapters].freeze

  # The command, which reads every layer, and API files whose DSPy package (propose, streaming) holds no other.
  TOP = %w[cli source streaming].freeze

  module_function

  # Each file of the layers given, with the layers it names beyond those allowed; errors, Secrets and version serve all.
  def stray(layers, allowed)
    Dir[File.join(LIB, "{#{layers.join(",")}}{.rb,/**/*.rb}")].filter_map do |file|
      beyond = named(file).uniq - allowed - [:shared]

      [file.delete_prefix("#{LIB}/"), beyond] if beyond.any?
    end
  end

  # A layer's directory and entry file, the shared files, the API's folders, a folder named for no layer, else the API.
  def layer(file)
    relative = file.delete_prefix("#{LIB}/")
    head = relative.split("/").first.delete_suffix(".rb")

    return :shared if SHARED.include?(head)
    return :api if API.include?(head)
    return head.to_sym if LAYERS.include?(head) || relative.include?("/")

    :api
  end

  # Each file at the top that is not shared, a layer's entry or one of TOP.
  def loose
    Dir[File.join(LIB, "*.rb")].map { File.basename(_1, ".rb") } - SHARED - LAYERS - TOP
  end

  # Each API folder's file defining its folder's name in DSPyRb, as a namespace would, but predict/predict.rb's Predict.
  def nested
    Dir[File.join(LIB, "{#{API.join(",")}}", "**", "*.rb")].filter_map do |file|
      relative = file.delete_prefix("#{LIB}/")
      folder = relative.split("/").first
      named = tops(file).select { _1.downcase == folder }

      relative if named.any? && relative != "#{folder}/#{folder}.rb"
    end
  end

  # The name each class or module directly in `module DSPyRb` takes there: `module DSPyRb; class GEPA` takes GEPA.
  def tops(file)
    outer = Prism.parse_file(file).value.statements.body.grep(Prism::ModuleNode)
    inner = outer.flat_map { _1.body&.body.to_a }

    [*inner.grep(Prism::ClassNode), *inner.grep(Prism::ModuleNode)].map { _1.constant_path.slice.split("::").first }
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
    return [node.name] if node.is_a?(Prism::ConstantReadNode)

    # A path from ::, read from Object alone, as Ruby reads it.
    return [:Object, node.name] if node.parent.nil?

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
