# frozen_string_literal: true

module Support
  # A Settler of a traffic of one slot, on a channel whose Python the spec plays, and the calls it settles, each id 7.
  module Settling
    def self.included(group)
      group.include(ChannelPeer)

      group.let(:traffic) { DSPyRb::Runtime::Channel::Traffic.new(1) }

      group.let(:lines) { channel }

      group.let(:settler) { DSPyRb::Runtime::Channel::Settler.new(traffic, channel: lines) }
    end

    # A call holding the one slot, its line written to Python unless said otherwise.
    def admitted(written: true, **)
      exchange = call(7, window: 5, **)

      traffic.admit(exchange)
      exchange.written! if written
      exchange
    end

    # Whether another call takes the slot at once, rather than being refused once a short wait for room passes.
    def slot_free?
      stub_const("DSPyRb::Runtime::Channel::Traffic::ADMISSION", 0.2)

      other = call(8, window: 5)

      traffic.admit(other)
      traffic.drop(other)
      true
    rescue DSPyRb::Unavailable
      false
    end

    # Its reply, which its caller waited for.
    def completed(exchange, **reply)
      exchange.deliver(DSPyRb::Wire::Completed.new(id: 7, outputs: {}, **reply))

      exchange.wait { raise "no reply" }
    end

    def call(id, **)
      DSPyRb::Runtime::Channel::Exchange.new(DSPyRb::Wire::CallRequest.new(id:, **ChannelPeer::CALL), pooled: true, **)
    end
  end
end
