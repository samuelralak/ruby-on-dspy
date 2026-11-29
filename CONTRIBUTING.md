# Contributing

Code standards are in `AGENTS.md`.

## Set up a checkout

```bash
bundle install
bundle exec rake setup               # the specs' Python environment, in tmp/environment
bundle exec rake conformance:fetch   # the conformance cases' data files, once, in tmp/conformance
```

## Check a change

`bundle exec rake` runs every suite, linter and type checker on both sides, and must exit 0 with no warning:
rspec (the parity harness included), RuboCop, pytest, ruff (with COM812 as its own step), ruff format, mypy,
pyright and stubtest. After changing a wire struct, `bundle exec rake wire` writes Python's copy of the definition.

## The parity harness

`spec/parity/` runs each case twice on a stand-in provider, its helpers in `spec/support/parity/` and
`python/tests/support/parity/`: the Ruby program through dspy-rb, and the same program written by hand in Python DSPy,
its texts applied as GEPA applies them. The requests must match byte for byte, path, body and every header, through lm15
and LiteLLM alike, with the outputs and every raw instruction. Each rule has a control that must fail, stating how its
run must differ first. Rewrite the golden bodies with `bundle exec rake parity:golden` only after a DSPy bump; their
diff is the release note.

## The conformance suite

`spec/conformance/` runs DSPy's own docs examples the same way, its helpers in `spec/support/conformance/` and
`python/tests/support/conformance/`: each docs block's code as DSPy wrote it, beside a Ruby translation of its page,
compared request by request and outcome by outcome. `spec/fixtures/conformance/index.yml` gives every docs example's
status. `bundle exec rake conformance:live` runs the cases that call a model on real providers, with keys from the
environment, under a $1 cap; it costs money, so it is never part of `bundle exec rake`.

## Bumping DSPy

1. Pin the new version in `python/pyproject.toml` and `DSPyRb::DSPY_VERSION`, and relock.
2. Run `bundle exec rake parity:golden`, read the diff, then `bundle exec rake`.
3. Check each DSPy internal listed at the top of `python/dspy_rb/server/facts.py` against DSPy's upgrade guide.
4. Rerun the docs inventory on DSPy's checkout at the new tag, as
   `python/tests/support/conformance/inventory/__main__.py` says
   (`uv run python -m tests.support.conformance.inventory --tag X CHECKOUT NOTEBOOK...`, from `python/`), then
   `bundle exec rake conformance:index`, so the docs' code and the conformance index match the new docs.
5. Run `bundle exec rake conformance:live` once, under its cap.

## Commits

Conventional Commits, `type(scope): summary`, with a title of 50 characters or fewer, prefix included. A body, when
there is one, is a few short bullets. Commit only the paths you changed.

## Issues and pull requests

Open an issue at https://github.com/samuelralak/ruby-on-dspy/issues with what you ran, what you expected and what
happened, and the output of `bundle exec dspy-rb doctor`. A pull request names the issue it closes, keeps to one
concern, and passes `bundle exec rake`.
