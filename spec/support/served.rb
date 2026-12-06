# frozen_string_literal: true

require "socket"

module Support
  # A URL on 127.0.0.1 for the block, as a loader downloads from, with no network.
  module Served
    module_function

    # Answers every request with `body` as `type`, then stops as the block ends.
    def at(body, type)
      server = TCPServer.new("127.0.0.1", 0)
      answering = Thread.new { loop { answer(server.accept, body, type) } }

      yield "http://127.0.0.1:#{server.addr[1]}/"
    ensure
      answering&.kill
      server&.close
    end

    def answer(client, body, type)
      client.readpartial(65_536)
      client.write("HTTP/1.1 200 OK\r\nContent-Type: #{type}\r\nContent-Length: #{body.bytesize}\r\n\r\n", body)
    ensure
      client.close
    end
  end
end
