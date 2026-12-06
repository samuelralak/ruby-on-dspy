# frozen_string_literal: true

capitals = %w[Paris Tokyo Nairobi Lima]
random = DSPyRb::PythonRandom[0]

p random.shuffle(capitals)
p random.shuffle(capitals)
p random.sample(capitals, 2)
p capitals.shuffle(random: Random.new(0))
