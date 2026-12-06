# frozen_string_literal: true

history = DSPyRb::History[messages: [{ message: "Where is my order 3310?", reply: "It ships today." }]]
turn = { message: "Which day will it arrive?", reply: "Friday." }

history = DSPyRb::History[messages: [*history.messages, turn]]

pp history.messages
