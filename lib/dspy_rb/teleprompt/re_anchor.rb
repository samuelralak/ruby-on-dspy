# frozen_string_literal: true

module DSPyRb
  # DSPy's ReAnchor, which fits each decision's threshold, cuts or weights to the metric: DSPyRb::ReAnchor[metric:].
  class ReAnchor < Optimizer
    OPTIONS = Wire::ReAnchorOptions
    COMPILING = Wire::ReAnchorCompile

    # The last compile's scores before and after and its row for each output, as DSPy keeps it; {} before one.
    option :report, Wire::Types::Strict::Hash, default: proc { Values::Types.frozen({}) }

    private

    def kept(report)
      @report = report
    end
  end
end
