class CallResult:
    outputs: list[str | dict[str, object]]
    usage: dict[str, object]
    cost: float | None
    response_model: str | None
    cache_hit: bool
    cost_details: dict[str, object]
