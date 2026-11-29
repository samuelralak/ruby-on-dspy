# frozen_string_literal: true

# Copied and translated from DSPy's docs under DSPy's MIT licence, whose notice is spec/conformance/LICENSE-DSPy.

module Conformance
  module Examples
    # index: the home page's hero and feature cards (docs/docs/js/hero-interactive.js, docs/overrides/home.html).
    class Home
      include Translation

      attr_reader :extract, :classify

      # The message and calendar the page leaves undefined.
      INBOX_MESSAGE = "Team offsite on Friday, 4 December, at 10am in Building 4."

      # A calendar with no conflicts.
      class Calendar
        def conflict?(_date)
          false
        end
      end

      # #2: every field the hero adds, as the docs inventory lists them.
      class ExtractEvent < DSPyRb::Signature
        instructions "Extract event details from an email."

        input :email
        output :event_name
        output :date
        output :location
        output :rsvp_required, DSPyRb::Types::Boolean
        output :attendees, DSPyRb::Types::List[String]
        output :urgency, DSPyRb::Types::Literal["low", "medium", "high"]
        output :duration_minutes, Integer
        output :is_virtual, DSPyRb::Types::Boolean
        output :calendar, DSPyRb::Types::Literal["work", "personal"]
        input :subject
      end

      # #3's check_calendar, on the calendar it is given.
      class CheckCalendar < DSPyRb::Tool
        extend Dry::Initializer

        desc "Check for scheduling conflicts."
        arg :date, String

        option :calendar, reader: :private

        def call(date:)
          calendar.conflict?(date)
        end
      end

      # #4.
      class Triage < DSPyRb::Signature
        instructions "Route a support ticket."

        input :ticket
        output :urgency, DSPyRb::Types::Literal["low", "high"]
        output :team
      end

      # #5's search, which the page leaves undefined.
      class Search < DSPyRb::Tool
        desc "Search the help centre."
        arg :query, String

        def call(query:)
          [query]
        end
      end

      def block2
        ExtractEvent
      end

      def block3
        @extract = DSPyRb::ReAct[ExtractEvent, tools: [CheckCalendar.new(calendar: Calendar.new)]]

        show extract.call(email: INBOX_MESSAGE)
      end

      def block4
        Triage
      end

      def block5
        @classify = DSPyRb::Predict[Triage]
        @classify = DSPyRb::ChainOfThought[Triage]
        @classify = DSPyRb::ReAct[Triage, tools: [Search.new]]
      end
    end
  end

  module Cases
    HOME_GIVEN = Given.new(
      python: <<~PYTHON,
        import types
        from typing import Literal

        inbox_message = "Team offsite on Friday, 4 December, at 10am in Building 4."
        calendar = types.SimpleNamespace(has_conflict=lambda date: False)


        def search(query: str) -> list[str]:
            """Search the help centre."""
            return [query]
      PYTHON
      because: "the home page's code imports no Literal and leaves the message, the calendar and search undefined"
    )

    # The event's fields as submit gives them.
    EVENT = {
      event_name: "Team offsite",
      date: "2026-12-04",
      location: "Building 4",
      rsvp_required: false,
      attendees: ["Team"],
      urgency: "low",
      duration_minutes: 60,
      is_virtual: false,
      calendar: "work"
    }.freeze

    HOME = [
      Case.new(
        example: "index#3",
        translation: Examples::Home,
        outcomes: ["shown"],
        given: HOME_GIVEN,
        script: [
          turn("Done.", ["submit", EVENT], match: "2026-12-04"),
          turn("Check.", ["check_calendar", { date: "2026-12-04" }])
        ],
        live: true
      ),
      Case.new(example: "index#5", translation: Examples::Home, outcomes: ["classify"], given: HOME_GIVEN)
    ].freeze
  end
end
