# frozen_string_literal: true

require_relative "descriptor"
require_relative "python_views"

module DSPyRb
  module Wire
    # The wire's structs as data, and the two files written from it for Python.
    module Manifest
      ROOT = File.expand_path("../../python/dspy_rb/wire", __dir__)

      # What both sides hold alike, written for Python as its constants.
      CONSTANTS = {
        "protocol" => PROTOCOL,
        "package" => VERSION,
        "requests_fd" => REQUESTS_FD,
        "replies_fd" => REPLIES_FD,
        "alive_interval" => ALIVE_INTERVAL,
        "key_like" => Secrets::KEY_LIKE.source,
        "cut_at" => Secrets::CUT_AT.source,
        "key_name" => Secrets::NAME.source,
        "query_name" => Secrets::QUERY.source,
        "queried" => Secrets::QUERIED,

        # Each word an annotation is written in, a composite's among them; Python refuses any other.
        "annotation_words" => Regexp.union(*DSPyRb::Types::ANNOTATIONS.values, "list", "dict", "Optional").source,

        # Python's re has no \K, which only narrows what Ruby replaces, so it finds the same passwords without it.
        "userinfo" => Secrets::USERINFO.source.sub("\\K", "")
      }.freeze

      # The unions Python's code names, beside the two its reader reads by.
      GROUPS = {
        "Request" => REQUESTS,
        "Reply" => REPLIES,
        "Callback" => CALLBACKS,
        "Pooled" => POOLED,
        "Called" => CALLED
      }.freeze

      # The groups Python's code checks a message against as it runs, as tuples.
      TUPLES = { "COUNTED" => COUNTED, "CALLED" => CALLED }.freeze

      class << self
        def files
          data = to_h

          {
            File.join(ROOT, "wire.json") => "#{JSON.pretty_generate(data)}\n",
            File.join(ROOT, "shapes.py") => PythonViews.render(data)
          }
        end

        def write
          files.each { |path, content| File.write(path, content) }
        end

        def stale
          files.reject { |path, content| File.exist?(path) && File.read(path) == content }.keys
        end

        def to_h
          {
            **CONSTANTS,
            "from_ruby" => tagged(FROM_RUBY),
            "from_python" => tagged(FROM_PYTHON),
            "groups" => GROUPS.transform_values { |group| group.map { Descriptor.named(_1) } },
            "tuples" => TUPLES.transform_values { |group| group.map { Descriptor.named(_1) } },
            "shapes" => shapes.to_h { [Descriptor.named(_1), keys(_1)] }
          }
        end

        private

        def shapes
          found = []
          pending = [*FROM_RUBY, *FROM_PYTHON]

          until pending.empty?
            shape = pending.shift

            next if found.include?(shape)

            found << shape
            pending.concat(shape.schema.keys.flat_map { held(_1.type) })
          end

          found.sort_by { Descriptor.named(_1) }
        end

        def held(type)
          if type.is_a?(::Class) && type < Shape then [type]
          elsif type.is_a?(Dry::Types::Sum) then held(type.left) + held(type.right)
          elsif type.respond_to?(:member) then held(type.member)
          elsif type.is_a?(Dry::Types::Map) then held(type.value_type)
          else []
          end
        end

        def tagged(shapes)
          { "type" => "tagged", "tag" => "kind", "shapes" => shapes.to_h { [_1.kind, Descriptor.named(_1)] } }
        end

        def keys(shape)
          shape.schema.keys.to_h do |key|
            rule = { "required" => key.required?, "value" => Descriptor.of(key.type) }

            rule["default"] = default(key.type) if key.type.default?
            [key.name.to_s, rule]
          end
        end

        def default(type)
          (type.is_a?(Dry::Types::Enum) ? type.type : type).value
        end
      end
    end
  end
end
