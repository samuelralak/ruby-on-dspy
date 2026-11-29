"""The conformance cases' reader of a program, which both sides go through, so a blind spot in it would hide on both."""

from typing import Literal

import dspy

from tests.support.conformance.seen import seen


class Triage(dspy.Signature):
    """Route a support ticket."""

    ticket: str = dspy.InputField()
    urgency: Literal["low", "high"] = dspy.OutputField()
    team: str = dspy.OutputField()


def search(query: str) -> list[str]:
    """Search the help centre."""
    return [query]


def test_a_predictor_is_read_whole_each_fields_role_type_prefix_and_description_among_it() -> None:
    """The home page's Triage, as index#5 shows it: its instructions, each field as DSPy holds it, and its demos."""
    fields = [
        ["ticket", {"role": "input", "type": "str", "prefix": "Ticket:", "desc": "${ticket}"}],
        [
            "urgency",
            {"role": "output", "type": "typing.Literal['low', 'high']", "prefix": "Urgency:", "desc": "${urgency}"},
        ],
        ["team", {"role": "output", "type": "str", "prefix": "Team:", "desc": "${team}"}],
    ]
    demo = {
        "Example": [["ticket", "I was charged twice."], ["urgency", "high"], ["team", "billing"]],
        "input_keys": ["ticket"],
    }
    predictor = dspy.Predict(Triage)

    predictor.demos = [
        dspy.Example(ticket="I was charged twice.", urgency="high", team="billing").with_inputs("ticket"),
    ]

    assert seen(predictor) == {
        "Program": {
            "predictors": {"self": {"instructions": "Route a support ticket.", "fields": fields, "demos": [demo]}},
            "react": {},
        },
    }


def test_an_agent_is_read_with_its_tools_and_its_turn_budget() -> None:
    """A ReAct's tools by their names, descriptions and arguments, DSPy's submit among them, and its max_iters."""
    program = seen(dspy.ReAct(Triage, tools=[search], max_iters=3))

    assert isinstance(program, dict)
    assert isinstance(program["Program"], dict)
    assert program["Program"]["react"] == {
        "self": {
            "tools": [
                {"Tool": {"name": "search", "desc": "Search the help centre.", "args": {"query": {"type": "string"}}}},
                {
                    "Tool": {
                        "name": "submit",
                        "desc": "Submit the final outputs for the task.",
                        "args": {
                            "urgency": {"enum": ["low", "high"], "type": "string", "description": "${urgency}"},
                            "team": {"type": "string", "description": "${team}"},
                        },
                    },
                },
            ],
            "max_iters": 3,
        },
    }
