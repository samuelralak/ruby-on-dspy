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
result.spend.calls.first.usage
```

Each output is a reader, `result.category`, and `result[:category]` reads it as DSPy's `result["category"]` does. A
signature, and `Prediction[...]` itself, refuse an output named after one of `Prediction`'s own methods (`values`,
`spend`, `hash` and the like), which would hide it.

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

A prediction carries its `spend`, and so does each error a request that spent raises (`DSPyError`, `Stopped`,
`Cancelled`): `calls`, each `Call` as it completed; `unrecorded`, the calls Python made but could not record (an
internal of DSPy's that moved, a host's LM of another shape), 0 when every call is in `calls`; and `running`, the calls
still running as Python replied. A program's spend sums its predictors'. When `unrecorded` is not 0, spend is at least
what `calls` shows. `on_call` sees each `Call` as it completes, a running one too, on the waiting thread and on several
threads at once; a listener that raises cancels its request.

`named_predictors`, `instructions` and `with_instructions(texts)` give a tuner what it needs, and each `Call` carries
the raw instruction its predictor held. On a predictor, `instruction` is the text DSPy holds (DSPy's default, read
back, when none was given) and `given_instruction` the text given, or nil; a program's `instructions` maps each name
to its predictor's `instruction`. A job posted to a thread pool takes the poster's context through
`DSPyRb.capture { ... }`.

## Good to know

- `Predict` and `ChainOfThought` are built with `[]` alone, which takes DSPy's arguments as keywords, so a misspelled
  option raises; `LM[...]` and `Prediction[...]` are values made the same way.
- `DSPyRb.context(lm:, adapter:)` overrides the outer context's; one left out, or `nil`, keeps the outer one, so an
  inner block cannot clear back to the configured LM.
- A host's stop unwinds `forward` by `throw`: every `ensure` runs and no `rescue` does, so a Rails (7.1 or later)
  transaction block it leaves commits. Roll back in an `ensure` where that matters.
- `with_instructions` copies a program with `dup`: its predictors are replaced, but any other instance variable (a
  cache, a log) is shared by the copies and by trials run at once.
- A Ruby-side timeout (`Timeout.timeout`, Rack::Timeout) cancels its request: Python starts no new model call or
  callback for it, but a call already in flight finishes and is paid for, and still reaches `on_call`. Give the LM its
  own `timeout:` to bound one call.
- With a uv newer than 0.9.5 on the PATH, `setup` may install a newer CPython 3.12 patch than the pinned uv would;
  `hello` checks the minor only.

## Memory

A spawned Python lives as long as its Ruby process, so it keeps at most `threads` calls of DSPy's history (8 by
default): in DSPy's global history, and on each of the up to 64 LMs it keeps. Fewer would not do, since DSPy trims a
history by an unlocked check and pop. A host's own LMs and global history keep the host's settings. Measured as
resident memory (`ps -o rss`, macOS arm64) on the stand-in provider: 242 MB after `hello`, and about 260 MB, flat,
over 4,000 calls of about 10 KB on 8 threads.

## Supported versions

- Ruby 3.2 or later.
- DSPy 3.5.0 on CPython 3.12, which `dspy-rb setup` installs; the gem refuses a Python serving any other.
- macOS and Linux, on arm64 and x86_64.
