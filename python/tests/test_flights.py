"""The flights: a chain stopped anywhere stops the whole of it, a cancel finds its flight, and DSPy's workers see it."""

import dspy
from dspy.utils.parallelizer import ParallelExecutor

from dspy_rb.server import flights
from dspy_rb.server.flights import Flight, Flights


def test_a_flight_has_stopped_when_it_or_any_flight_it_was_made_within_has() -> None:
    """A cancel or an answer anywhere up the chain stops every flight below it."""
    top = Flight(1)
    middle = Flight(2, parent=top)
    bottom = Flight(3, parent=middle)

    assert not bottom.stopped()

    top.finished = True

    assert bottom.stopped()
    assert Flight(4, parent=Flight(5, cancelled=True)).stopped()


def test_a_cancel_finds_its_open_flight_and_leaves_the_rest() -> None:
    """A cancel marks the open flight it names; one already finished, or unknown, changes nothing."""
    table = Flights()
    open_flight = table.open(1, "answer", None)
    other = table.open(2, None, None)

    table.cancel(1)
    table.finish(other)
    table.cancel(2)
    table.cancel(3)

    assert (open_flight.cancelled, other.cancelled, other.finished) == (True, False, True)


def test_dspys_worker_threads_see_the_flight_of_the_request_they_serve() -> None:
    """The flight travels in DSPy's settings, which its ParallelExecutor copies into every worker."""
    flight = Flight(7)

    with dspy.context(**{flights.KEY: flight}):
        seen = ParallelExecutor(num_threads=2).execute(lambda _: flights.current(), [1, 2, 3])

    assert seen == [flight, flight, flight]
    assert flights.current() is None
