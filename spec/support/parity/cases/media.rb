# frozen_string_literal: true

module Parity
  module Cases
    # Each run's media, made as its call comes, as a Ruby user makes them.
    VIEWS = {
      "paths" => lambda {
        {
          photo: DSPyRb::Image.from_path(media("photo.png")),
          clip: DSPyRb::Audio.from_path(media("clip.wav")),
          papers: [DSPyRb::Types::File.from_path(media("paper.pdf")), DSPyRb::Types::File.from_file_id("file-123")]
        }
      },
      "bytes" => lambda {
        paper = "data:application/pdf;base64,#{[File.binread(media("paper.pdf"))].pack("m0")}"

        { photo: DSPyRb::Image[File.binread(media("photo.gif"))], clip: nil, papers: [DSPyRb::Types::File[paper]] }
      },
      "arrays" => lambda {
        clip = DSPyRb::Audio.from_array([[0.5, -0.5], [0.25, -0.25]], sampling_rate: 8000)

        { photo: DSPyRb::Image["https://example.com/cat.png"], clip:, papers: [] }
      },
      "packed" => lambda {
        clip = DSPyRb::Audio.from_array(
          [1000, -1000, 0].pack("s<*"),
          sampling_rate: 8000,
          dtype: "int16",
          format: "flac"
        )

        { photo: DSPyRb::Image.from_path(media("photo.png")), clip:, papers: [] }
      },
      "positional" => lambda {
        {
          photo: DSPyRb::Image.from_path(media("photo.png")),
          clip: DSPyRb::Audio[[0.1, 0.2], dtype: "float32"],
          papers: []
        }
      }
    }.freeze

    def self.media(name)
      File.join(Support::ROOT, "spec", "fixtures", "media", name)
    end

    # Whether the history holds the photo and the shelf's pictures as images, as DSPy's holds them.
    PICTURED = lambda do |_example, prediction|
      first = prediction.history.messages.first

      [first["photo"], *first.dig("tool_calls", "tool_call_results", "tool_call_results", 0, "value")].all?(DSPyRb::Image)
    end

    # Whether the trace's first step was given the photo as an image, and the history holds it and the pictures as such.
    SEEN = ->(example, prediction, trace) { trace.first[1][:photo].is_a?(DSPyRb::Image) && PICTURED[example, prediction] }

    # A Module's ReAct given a photo evolved by GEPA on a row it gets wrong, its proposer shown the photo, then right.
    def self.evolved_pictured
      options = { max_metric_calls: 4, reflection_minibatch_size: 1, track_stats: true }
      optimizer = DSPyRb::GEPA[metric: Programs.method(:feedback), reflection_lm: DSPyRb.config.lm, **options]
      trainset = [DSPyRb::Example[question: "What is on the shelf?", answer: "A cup."].with_inputs(:question)]

      Programs::Compiled.new(Programs::Shelving.new, optimizer, trainset:, compiling: { valset: trainset })
    end

    # Each run's media made by other constructors; the second's GIF bytes Pillow encodes again, alike on every platform.
    MEDIA = [
      Case.new(
        name: "an Image, an Audio and Files as inputs",
        reference: "media",
        program: -> { Programs::Viewing.new(VIEWS) },
        runs: VIEWS.keys.map { Run.new(inputs: { run: _1 }) },
        controls: [Control.new(name: "a photo sent as its data URI in text", reference: "media.as_text")]
      ),
      evaluated(
        name: "a Module's ReAct given a photo, its tool giving pictures, its history's images back and forth",
        reference: "evaluate.pictured",
        program: evaluating(-> { Programs::Shelving.new }, PICTURED),
        script: [turn(SUBMIT, match: "shelf.png"), turn([{ name: "shelf", args: {} }])],
        controls: [Control.new(name: "the pictures given as their fields", reference: "evaluate.pictured.fields")]
      ),
      evaluated(
        name: "a Module's ReAct given a photo, its tool giving pictures, under the JSON adapter's native tool calls",
        reference: "evaluate.pictured",
        program: evaluating(-> { Programs::Shelving.new }, PICTURED),
        script: [turn(SUBMIT, match: "shelf.png", native: true), turn([{ name: "shelf", args: {} }], native: true)],
        adapter: DSPyRb::Adapter.json,
        controls: [Control.new(name: "the pictures given as their fields", reference: "evaluate.pictured.fields")]
      ),
      Case.new(
        name: "a Module's ReAct whose tool gives a pictured Prediction, its history given on to a Predict",
        reference: "media.followed",
        program: -> { Programs::Shelving.new(Programs::Shelving::Noted.new, follow: true) },
        runs: [Run.new(inputs: { question: "What is on the shelf?" })],
        script: [
          { match: "Turn 9.", fields: { next_thought: "Done.", answer: "A mug." } },
          turn(SUBMIT, match: "a shelf"),
          turn([{ name: "shelf", args: {} }])
        ],
        adapter: DSPyRb::Adapter.chat
      ),
      Case.new(
        name: "GEPA over a Module's ReAct given a photo, its proposer shown the pictures, then a call",
        reference: "optimizers.gepa.pictured",
        program: -> { evolved_pictured },
        runs: [Run.new(inputs: { question: "What is on the shelf?" })],
        script: [
          { match: "current_instruction", fields: { new_instruction: "Look closely." } },
          turn([{ name: "submit", args: { answer: "A cup." } }], match: "Look closely."),
          turn([{ name: "submit", args: { answer: "A mug." } }], match: "shelf.png"),
          turn([{ name: "shelf", args: {} }])
        ],
        adapter: DSPyRb::Adapter.chat,
        judges: [nil],
        at_once: true
      )
    ].freeze
  end
end
