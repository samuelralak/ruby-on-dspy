# frozen_string_literal: true

summarize = DSPyRb::Predict["ticket -> summary"]
short = summarize.with_instructions("Sum up the ticket in a few words.")

p summarize.instruction
p short.instruction
p summarize.given_instruction
