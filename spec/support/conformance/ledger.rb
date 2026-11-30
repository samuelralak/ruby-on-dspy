# frozen_string_literal: true

module Conformance
  # The live run's spend, every call priced as it completes against the run's dated table, a call after a stop too:
  # it stops the run once the calls that may be in flight could pass the cap, and at any call whose price is unknown,
  # which it never counts as nothing, a failed call among them, named with its failure.
  class Ledger
    extend Dry::Initializer

    # Dollars per million tokens, input then output, read from each provider's page on 2026-11-27 (design 5.5).
    PRICES = {
      "openai/gpt-4o-mini" => [0.15, 0.60],
      "anthropic/claude-haiku-5-5" => [0.10, 0.50],
      "gemini/gemini-3.1-flash-lite" => [0.25, 1.50]
    }.freeze

    CAP = 1.0

    # Thrown past every rescue, as a host's stop is, to the live run's catch, with the reason it stopped.
    STOP = :conformance_ledger_stop

    # Raised off the run's thread, where no catch waits, its message the reason: as a listener's raise, it ends the
    # outermost request the call was made under.
    class Over < StandardError; end

    option :cap, default: proc { CAP }, reader: :private
    option :prices, default: proc { PRICES }, reader: :private

    # The most calls in flight at once, each of which may cost as much as the dearest so far: reserved, so those
    # already sent when it stops cannot pass the cap.
    option :at_once, default: proc { 1 }, reader: :private

    # The thread of the run's catch: a call reported on another, as a callback's request or a late call's follower
    # reports it, raises Over there.
    option :owner, default: proc { Thread.current }, reader: :private
    option :lock, default: proc { Mutex.new }, reader: :private
    option :spent, default: proc { 0.0 }
    option :dearest, default: proc { 0.0 }, reader: :private
    option :stopped, default: proc {}

    # DSPyRb.context's on_call, run where the call's request is waited for: on the run's thread a stop is thrown,
    # ending that request; on another, Over is raised.
    def call(call)
      reason = lock.synchronize { add(call) }

      return unless reason

      throw STOP, reason if Thread.current == owner

      raise Over, reason
    end

    # Its block under the stop: the reason a throw or Over carried, else the ledger's own when the block ended with it
    # stopped and nothing carried it out, as when the block rescued Over; nil when it never stopped.
    def capped
      catch(STOP) do
        yield

        stopped
      end
    rescue Over => e
      e.message
    end

    private

    # The reason to stop, kept once given, so a call reported later stops too.
    def add(call)
      price = price(call)

      # Its running sums, written under the lock.
      @spent += price.to_f
      @dearest = [dearest, price.to_f].max
      @stopped ||= unpriced(call) unless price
      @stopped ||= over if spent + (at_once * dearest) > cap

      stopped
    end

    # Why a call has no price: its failure when it failed, such as a refusal for want of credit.
    def unpriced(call)
      return "a call to #{call.model} has no known price" unless call.error

      "a call to #{call.model} failed: #{call.error.ancestry.first}: #{call.error.message}"
    end

    def over
      format("the calls in flight could pass the $%<cap>.2f cap, $%<spent>.4f spent", cap:, spent:)
    end

    # Unknown for a model the table lacks, or a call with no usage or no cost of DSPy's.
    def price(call)
      input, output = prices[call.model]

      return if input.nil? || call.usage.nil? || call.cost.nil?

      ((call.usage.prompt_tokens * input) + (call.usage.completion_tokens * output)) / 1_000_000.0
    end
  end
end
