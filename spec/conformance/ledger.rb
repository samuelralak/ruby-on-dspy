# frozen_string_literal: true

module Conformance
  # The live run's spend, each call priced as it completes against the run's dated table: it stops the run before the
  # next call once that call could pass the cap, and at any call whose price is unknown, which it never counts as
  # nothing.
  class Ledger
    extend Dry::Initializer

    # Dollars per million tokens, input then output, read from each provider's page on 2026-11-27 (design 5.5).
    PRICES = {
      "openai/gpt-4o-mini" => [0.15, 0.60],
      "anthropic/claude-haiku-5-5" => [0.10, 0.50],
      "gemini/gemini-2.5-flash-lite" => [0.10, 0.40]
    }.freeze

    CAP = 1.0

    # Thrown past every rescue, as a host's stop is, to the live run's catch, with the reason it stopped.
    STOP = :conformance_ledger_stop

    option :cap, default: proc { CAP }, reader: :private
    option :prices, default: proc { PRICES }, reader: :private
    option :lock, default: proc { Mutex.new }, reader: :private
    option :spent, default: proc { 0.0 }
    option :dearest, default: proc { 0.0 }, reader: :private
    option :stopped, default: proc {}

    # DSPyRb.context's on_call, which runs on the caller's thread as it waits, so a throw ends its request.
    def call(call)
      reason = lock.synchronize { stopped || add(call) }

      throw STOP, reason if reason
    end

    private

    # Its reason to stop, or none; the next call is taken to cost as much as the dearest so far.
    def add(call)
      price = price(call)

      # Kept, so a call reported later stops too.
      return @stopped = "a call to #{call.model} has no known price" unless price

      # Its running sums, written under the lock.
      @spent += price
      @dearest = [dearest, price].max

      return if spent + dearest <= cap

      @stopped = format("the next call could pass the $%<cap>.2f cap, $%<spent>.4f spent", cap:, spent:)
    end

    # Unknown for a model the table lacks, or a call with no usage or no cost of DSPy's.
    def price(call)
      input, output = prices[call.model]

      return if input.nil? || call.usage.nil? || call.cost.nil?

      ((call.usage.prompt_tokens * input) + (call.usage.completion_tokens * output)) / 1_000_000.0
    end
  end
end
