# frozen_string_literal: true

module Conformance
  # The live run's spend, priced per call: it stops before the calls in flight could pass the cap, or at one unpriced.
  class Ledger
    extend Dry::Initializer

    # Dollars per million tokens, input then output: luna's from DSPy's own list, the others' pages on 2026-11-27.
    PRICES = {
      "openai/gpt-6-luna" => [0.10, 0.50],
      "anthropic/claude-haiku-5-5" => [0.10, 0.50],
      "gemini/gemini-3.1-flash-lite" => [0.25, 1.50]
    }.freeze

    # With 16 calls a stop lets go at $0.007 each, $0.272 at most; with the gap's $0.155, within the approved $0.43.
    CAP = 0.16

    # Thrown past every rescue to the live run's catch, with the reason it stopped.
    STOP = :conformance_ledger_stop

    # Raised off the run's thread, where no catch waits; as a listener's raise, it ends the call's outermost request.
    class Over < StandardError; end

    option :cap, default: proc { CAP }, reader: :private
    option :prices, default: proc { PRICES }, reader: :private

    # The most calls in flight at once, each reserved at the dearest price so far; CAP's margin covers a dearer one.
    option :at_once, default: proc { 1 }, reader: :private

    # The thread of the run's catch: a call reported on another thread raises Over there.
    option :owner, default: proc { Thread.current }, reader: :private
    option :lock, default: proc { Mutex.new }, reader: :private
    option :spent, default: proc { 0.0 }
    option :dearest, default: proc { 0.0 }, reader: :private
    option :stopped, default: proc {}

    # DSPyRb.context's on_call: on the run's thread a stop is thrown, ending the request; on another, Over is raised.
    def call(call)
      reason = lock.synchronize { add(call) }

      return unless reason

      throw STOP, reason if Thread.current == owner

      raise Over, reason
    end

    # DSPyRb.context's before_call: no call goes out once the ledger has stopped.
    def gate(_pending)
      raise Over, stopped if stopped
    end

    # Its block under the stop: the reason carried out, else the ledger's own if it stopped (Over rescued); else nil.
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

    # Why a call with no price stops the run, naming its failure if it failed; nil for a refusal, which billed nothing.
    def unpriced(call)
      return "a call to #{call.model} has no known price" unless call.error
      return if refused?(call)

      "a call to #{call.model} failed: #{call.error.ancestry.first}: #{call.error.message}"
    end

    # A provider's refusal with no tokens, as for want of credit; a retryable error may bill (utils/exceptions.py:269).
    def refused?(call)
      tokens = call.usage.to_h.values_at(:prompt_tokens, :completion_tokens).sum(&:to_i)

      call.error.ancestry.include?("LMProviderError") && !call.error.retryable && tokens.zero?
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
