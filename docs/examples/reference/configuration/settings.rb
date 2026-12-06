# frozen_string_literal: true

p DSPyRb.config.threads

DSPyRb.config.threads = 16
DSPyRb.config.env = { "HF_HOME" => "/var/cache/huggingface" }

p DSPyRb.config.threads
p DSPyRb.config.env
