dspy-rb binds Python DSPy 3.5.0 for Ruby; it is not DSPy.rb, which is a separate Ruby port.

You write only Ruby. Real Python DSPy builds and runs each predictor, in a Python process the gem manages.

## Install

```ruby
# Gemfile
gem "dspy-rb"
```

```bash
bundle install
bundle exec dspy-rb setup    # CPython 3.12, DSPy 3.5.0 and every package pinned, in one locked environment
bundle exec dspy-rb doctor   # uv, the folders, the versions Python serves, and a round trip with no model call
```

`setup` uses the uv on the PATH when it is 0.9.5 or later. Otherwise it fetches the pinned uv release for this
machine from uv's GitHub releases, checks it against the SHA-256 the gem itself pins for that machine (macOS and Linux,
arm64 and x86_64, glibc and musl), and keeps it in the environment, never touching your own install. A failed fetch or
an unreadable archive is a `SetupError` naming what failed. It then installs CPython 3.12 into the environment's shared folder and syncs the locked
packages. In a Docker image, run `setup` at build time.

The environment lives in `~/.cache/dspy-rb`, or wherever `DSPY_RB_ENVIRONMENT` names, so the command and the app
agree. To set up offline, place a uv binary at `<environment>/uv/0.9.5/uv` (or have one on the PATH), and let uv find
CPython and the packages in its own caches (`UV_PYTHON_CACHE_DIR`, `UV_OFFLINE`).

## Use

```ruby
DSPyRb.configure do |c|
  c.lm = DSPyRb::LM["openai/gpt-4.1-mini", temperature: 1.0, max_tokens: 16_384]
  c.adapter = DSPyRb::Adapter.chat
  c.env = { "OPENAI_API_KEY" => Rails.application.credentials.openai_api_key }   # read once, as Python starts
end

class TriageTicket < DSPyRb::Signature
  instructions "Classify the support ticket."
  input :ticket, String
  output :category, DSPyRb::Types::Literal["billing", "bug", "other"]
end

result = DSPyRb::Predict[TriageTicket].call(ticket: "The export button crashes the app.")
result.category
result.calls.first.usage
```

Each output is a reader, `result.category`, and `result[:category]` reads it as DSPy's `result["category"]` does. A
signature refuses an output named after one of `Prediction`'s own methods (`values`, `calls`, `hash` and the like),
which would hide it.

A program is a `DSPyRb::Module`. Its `forward` calls the predictors held in its instance variables and returns a
`DSPyRb::Prediction`, made as DSPy's is: `DSPyRb::Prediction[answer: "Paris"]`.

```ruby
class Answer < DSPyRb::Module
  def initialize
    super
    @answer = DSPyRb::ChainOfThought["question -> answer", reasoning: :written]
  end

  def forward(question:) = @answer.call(question:)
end

Answer.new.call(question: "Who wrote Hamlet?").answer
DSPyRb.context(lm: DSPyRb::LM["openai/gpt-4.1"]) { Answer.new.call(question: "...") }   # another model for one block
```

Every reply that carries model calls also counts the ones Python made but could not record (an internal of DSPy's
that moved, a host's LM of another shape): `result.unrecorded`, and `unrecorded` on `DSPyError` and `Stopped`, is 0
when every call is in `calls`, and a program's sums its predictors'. When it is not 0, spend is at least what
`calls` shows.

`named_predictors`, `instructions` and `with_instructions(texts)` give a tuner what it needs, and each `Call` carries
the raw instruction its predictor held. On a predictor, `instruction` is the text DSPy holds (DSPy's default, read
back, when none was given) and `given_instruction` the text given, or nil; a program's `instructions` maps each name
to its predictor's `instruction`. A job posted to a thread pool takes the poster's context through
`DSPyRb.capture { ... }`.

## Good to know

- `LM`, `Predict` and `ChainOfThought` are values made with `[]`, as `Prediction[...]` is: their `new` takes the
  struct's own attributes, not DSPy's arguments.
- `DSPyRb.context(lm:, adapter:)` overrides the outer context's; one left out, or `nil`, keeps the outer one, so an
  inner block cannot clear back to the configured LM.
- A host's stop unwinds `forward` by `throw`: every `ensure` runs and no `rescue` does, so a Rails (7.1 or later)
  transaction block it leaves commits. Roll back in an `ensure` where that matters.
- `with_instructions` copies a program with `dup`: its predictors are replaced, but any other instance variable (a
  cache, a log) is shared by the copies and by trials run at once.
- A Ruby-side timeout (`Timeout.timeout`, Rack::Timeout) abandons a call Python goes on running and paying for: its
  facts never reach `on_call`, and Python's pool can hold more than `threads` calls. Give the LM its own `timeout:`.
- With a uv newer than 0.9.5 on the PATH, `setup` may install a newer CPython 3.12 patch than the pinned uv would;
  `hello` checks the minor only.

## Memory

A spawned Python lives as long as its Ruby process, so it keeps at most `threads` calls of DSPy's history (8 by
default): in DSPy's global history, and on each of the up to 64 LMs it keeps. Fewer would not do, since DSPy trims a
history by an unlocked check and pop. A host's own LMs and global history keep the host's settings. Measured on the
stand-in provider with a 4 KB input, 8 threads and 10,000 calls: about 83 MB resident throughout, where DSPy's own
bounds (10,000 calls each) grew to 180 MB, about 9 MB more each 1,000 calls.

## Develop

`bundle exec rake setup` builds the specs' environment in `tmp/environment`. `bundle exec rake` runs every suite,
linter and type checker on both sides: rspec, RuboCop, pytest, ruff, mypy, pyright and stubtest. `CONTRIBUTING.md`
holds the standards, and `bundle exec rake wire` writes the wire's definition for Python after a struct changes.

The parity harness (`spec/parity/`, `python/parity/`) runs each case twice on a stand-in provider: the Ruby program
through dspy-rb, and the same program written by hand in Python DSPy, its texts applied as GEPA applies them. The
requests must match byte for byte, path, body and every header, through lm15 and LiteLLM alike, with the outputs and
every raw instruction. Each rule has a mistake it must catch, and each such control states how its run must differ
first (what it raised, its requests' count, bodies, headers or outcomes), so a control broken another way fails. After a DSPy bump, `bundle exec rake parity:golden` rewrites the golden bodies; their diff is the release note.

## Changes during the build

These change the approved design (`dspy-rb-design-v4.1.md`), each on the owner's ruling or for the reason given.

- **uv is no longer a prerequisite** (the owner): `setup` fetches the pinned uv 0.9.5 when none on the PATH will do,
  checking it against a SHA-256 the gem pins for each machine, never one fetched from the same release.
- **LiteLLM's default timeout is 600 s, not 6,000 s.** `welcome` reads it from LiteLLM's own resolver
  (`completion_timeout.py`): 6,000 is only the unset sentinel, which `completion()` replaces with 600.
- **LiteLLM's offline variables are set before LiteLLM loads, not before DSPy loads.** `python -m dspy_rb` imports
  the package, and so DSPy, before `__main__.py` runs; importing DSPy does not load LiteLLM, and a test pins that.
- **uv details:** `uv python install --no-bin`, since uv otherwise adds a `python3.12` link to `~/.local/bin`;
  a placeholder `version = "0"` in `pyproject.toml`, since a dynamic version makes uv build metadata; the locked
  sync was checked against a read-only project folder.
- **The wire's definition reaches Python twice, both generated** (the owner): `wire.json`, which the one reader
  checks every request against, and `shapes.py`, its typed views.
- **The constraints cross too** (the owner): `wire.json` carries each struct's constraints (a name's `min_size`, a
  count's `gteq`), Python's reader checks them, and Python checks each reply before writing it. A reply that would
  break the definition fails only its own request, naming the key; so does one Ruby's read refuses, named by its key
  path and never its values. Only a line that names no request loses the channel.
- **A describe DSPy cannot build is answered `failed`**, through the server's one mapping of errors to replies.
- **No call is left unanswered** (the owner): a BaseException that is not a declared stop ends the server. A spawned
  Python exits at once with one line on stderr; an attached `serve()` raises it to the host, but first stops taking
  requests: a queued call never starts, a running one finishes and replies, and nothing is written once `serve()` has
  returned.
- **`serve(channel, Hosting(...))`** (the owner's lint rules): the host's settings are one value, `dspy_rb.Hosting(lms=,
  deadline=, stops=, client_lms=)`, beside `threads`. `client_lms` defaults to False, since a host holds the money.
- **Attach mode does not survive fork** (the owner): the host's ends are made close-on-exec as Ruby attaches, and a
  forked child refuses on its first call with `SetupError` ("attach mode does not survive fork; spawn instead"),
  never touching its parent's ends. A `DSPY_RB_ATTACH` Ruby cannot use is a `SetupError` too.
- **`Stopped` is an ordinary `DSPyRb::Error`** (the owner): inside a program a stop unwinds by `throw`, which no
  `rescue` intercepts, and the outermost `Module#call` raises it once user code is unwound.
- **Typing stubs for DSPy** (`python/typings/`), which ships no types, so mypy and pyright check strictly. stubtest
  checks them against DSPy in the default `rake`, with each deliberate narrowing allowed in a group with its reason.
- **The string form of a signature names fields only.** Typed or described fields take the class form, so no
  Python annotation is ever written by hand.
- **The structure review** (the owner): the generators moved to `rakelib/`; the parity harness is split into
  `python/parity/` and `spec/parity/`.
- **Directories by concern** (the owner): `execution/`, `runtime/` and `setup/` on the Ruby side, `wire/` and
  `server/` on the Python side. The Python channel sits in `wire/`, since it carries the wire's lines and nothing else.
- **dry-rb throughout** (the owner): dry-initializer for every object with dependencies, its state declared as
  defaults and never set in a hand-written `initialize` (the `DSPyRb/HandWrittenInitialize` cop), and `Dry::Struct`
  for values. The runtime is split by concern: `Runtime::Registry` (this process's one Python, the fork hook
  and exit), `Runtime::Startup` (spawn or attach, greet, check), `Runtime::Python` (a running one) and
  `Runtime::Child` (the spawned OS process).
- **Keys never print** (the owner): `DSPyRb.config.env` holds its variables in a value that prints their names only,
  and every wire struct, `DSPyRb::LM` among them, hides key-like values when inspected.
- **ruff's COM812 stays on.** Without it the formatter joins a long call's arguments onto one line.
- **`DSPyRb::LM.new(model, **options)` became `DSPyRb::LM[model, **options]`** (the owner). An LM is a value, so it is
  a strict `Dry::Struct`: an unknown or missing key raises, and nothing is dropped. `[]` is its named constructor, as
  `Prediction[**values]` mirrors DSPy's `Prediction(**values)`, so no `new` is overridden. `DSPyRb::LM` is the
  wire's own `Wire::LM`, as `Adapter` and `Call` are, and `api_key:` is refused in the one type that holds its options,
  whose constraint carries the refusal into `wire.json` for Python's reader.
- **`Predict.new(signature, **options)` became `Predict[signature, **options]`**, and the same for `ChainOfThought`
  (the owner). dry-initializer ignores an undeclared option, so `instruction: "x"` for `instructions:` was dropped
  without a word; as strict structs, a misspelled key or an extra argument raises.
