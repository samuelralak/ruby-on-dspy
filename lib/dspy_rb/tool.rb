# frozen_string_literal: true

module DSPyRb
  # A Ruby tool DSPy's ReAct calls: its name, description and arguments declared, its work done in `call`.
  class Tool
    # What an argument declared with no default holds: the model must give it.
    REQUIRED = Object.new.freeze

    class << self
      def inherited(subclass)
        super
        subclass.instance_variable_set(:@arguments, arguments.dup)
        subclass.instance_variable_set(:@desc, desc)
      end

      # The name the model calls it by: the one given, else its class's own in snake case, as DSPy takes a function's.
      def tool_name(name = nil)
        return @tool_name || snake_case if name.nil?

        @tool_name = Wire::Departure.taken(Wire::Types::Name, name.to_s, "#{self}.tool_name")
      end

      # Its description, given to DSPy exactly as written.
      def desc(text = nil)
        return @desc if text.nil?
        raise Error, "#{self}.desc takes text, not #{Error.class_of(text)}" unless text.is_a?(::String)

        @desc = text
      end

      # An argument, typed as a signature's field is; a default, declared here and nowhere else, makes it optional.
      def arg(name, type = nil, default: REQUIRED, desc: nil)
        name = name.to_s
        place = "#{self}.arg"

        Signature.refuse_name(name, place, "argument")
        raise Error, "#{place} takes no second argument named #{name}" if arguments.any? { _1.name == name }

        declared = { name:, type: type && Types.annotation(type, place), desc:, **given(default, place) }

        if history?(type)
          raise Error, "#{place} takes no History, which a Ruby tool would get as a plain Hash: declare a Dict"
        end

        (@arguments ||= []) << Wire::Departure.taken(Wire::ToolArg, declared.compact, place)
      end

      def arguments
        (@arguments || []).dup.freeze
      end

      # Python's description of it, once its `call` is checked to take what DSPy will give it.
      def description
        callable

        Wire::Tool.new({ name: tool_name, desc:, args: arguments }.compact)
      end

      # The declared default of each argument that is not required, which DSPy leaves out when the model does.
      def defaults
        arguments.reject(&:required).to_h { [_1.name.to_sym, Values::Types.frozen(_1.default)] }
      end

      private

      def callable
        return if declared_only?

        keywords = arguments.map { "#{_1.name}:" }.join(", ")
        reason = "#{tool_name}#call takes each declared argument, and only those, as a required keyword " \
                 "(#{keywords}): a default is declared in arg alone"

        raise Error, reason
      end

      # Each declared argument, and only those, a required keyword of `call`: the gem fills declared defaults.
      def declared_only?
        parameters = instance_method(:call).parameters
        taken = parameters.filter_map { |kind, name| name.to_s if kind == :keyreq }

        taken.sort == arguments.map(&:name).sort && parameters.none? { |kind, _| %i[req opt].include?(kind) }
      end

      # Held at any depth, since DSPy gives the function a History where Ruby would get a Hash.
      def history?(type)
        case type
        when Types::List, Types::Optional then history?(type.of)
        when Types::Dict then history?(type.key) || history?(type.value)
        else type.equal?(Types::History)
        end
      end

      # A default refused naming the declaration, as the wire's own check cannot.
      def given(default, place)
        return { required: true } if default.equal?(REQUIRED)

        { required: false, default: Wire::Json.value(default, "#{place}'s default") }
      end

      def snake_case
        raise Error, "a tool of a class with no name needs one: give it with tool_name" unless name

        name.split("::").last.gsub(/([A-Z]+)([A-Z][a-z])/, '\1_\2').gsub(/([a-z\d])([A-Z])/, '\1_\2').downcase
      end
    end

    def call(**)
      raise Error, "#{self.class} defines no call"
    end

    # DSPy's own JSON schema of its arguments, Tool.args, read back from Python.
    def args
      Execution::Step.new.tool(self.class.description).args
    end

    # DSPy's own text for it, str(tool), as ReAct shows it to a model that calls tools by text.
    def text
      Execution::Step.new.tool(self.class.description).text
    end
  end
end
