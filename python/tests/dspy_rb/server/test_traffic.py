"""The traffic: a chain stopped anywhere stops all of it, a cancel finds its exchange, and DSPy's workers see it."""

import dspy
from dspy.utils.parallelizer import ParallelExecutor

from dspy_rb.server import traffic
from dspy_rb.server.traffic import Exchange, Traffic
from dspy_rb.wire.shapes import Hello


def test_an_exchange_has_stopped_when_it_or_any_it_was_made_within_has() -> None:
    """A cancel or an answer anywhere up the chain stops every exchange below it."""
    top = Exchange(1)
    middle = Exchange(2, parent=top)
    bottom = Exchange(3, parent=middle)

    assert not bottom.stopped()

    top.finished = True

    assert bottom.stopped()
    assert Exchange(4, parent=Exchange(5, cancelled=True)).stopped()


def test_a_cancel_finds_its_open_exchange_and_leaves_the_rest() -> None:
    """A cancel marks the open exchange it names; one already finished, or unknown, changes nothing."""
    table = Traffic()
    open_exchange = table.open(Hello(id=1, protocol=2))
    other = table.open(Hello(id=2, protocol=2))

    table.cancel(1)
    table.finish(other)
    table.cancel(2)
    table.cancel(3)

    assert (open_exchange.cancelled, other.cancelled, other.finished) == (True, False, True)


def test_dspys_worker_threads_see_the_exchange_of_the_request_they_serve() -> None:
    """The exchange travels in DSPy's settings, which its ParallelExecutor copies into every worker."""
    exchange = Exchange(7)

    with dspy.context(**{traffic.KEY: exchange}):
        seen = ParallelExecutor(num_threads=2).execute(lambda _: traffic.current(), [1, 2, 3])

    assert seen == [exchange, exchange, exchange]
    assert traffic.current() is None


def test_a_call_goes_by_its_leafs_own_component_when_named_apart_else_by_its_requests() -> None:
    """A judge of one of DSPy's metrics names its calls apart; any other predictor's go by the request's component."""
    judge = dspy.Predict("question -> verdict")
    exchange = Exchange(1, "answer", named=((judge, "SemanticF1.module.predict"),))

    assert exchange.component_of(judge) == "SemanticF1.module.predict"
    assert exchange.component_of(dspy.Predict("question -> answer")) == "answer"
