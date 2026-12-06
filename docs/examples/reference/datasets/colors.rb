# frozen_string_literal: true

colors = DSPyRb::Dataset.colors(train_size: 4)

p colors.train.map(&:color)
p colors.dev.size
