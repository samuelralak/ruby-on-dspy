# frozen_string_literal: true

triage = DSPyRb::Predict[TriageTicket, instructions: "Triage the ticket. A double charge is always urgent."]
state = triage.dump_state

p state.keys
p state.dig("signature", "instructions")

loaded = DSPyRb::Predict[TriageTicket].load_state(state)

p loaded.given_instruction
