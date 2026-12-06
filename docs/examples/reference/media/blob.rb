# frozen_string_literal: true

pixel = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII="
image = DSPyRb::Image["data:image/png;base64,#{pixel}"]

p image.media_type
p image.to_blob.bytesize
