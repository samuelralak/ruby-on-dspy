# frozen_string_literal: true

capitals = %w[Paris Tokyo Nairobi Lima]

p DSPyRb::PythonRandom[0].shuffle(capitals)
p capitals.shuffle(random: Random.new(0))
