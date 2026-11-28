# Ruby on DSPy

Ruby bindings for [DSPy](https://dspy.ai).

Ruby on DSPy (`dspy-rb`) gives you DSPy's API in Ruby: signatures, predictors and modules are Ruby classes. When you call one, the real DSPy 3.5.0 runs it, in a Python process the gem installs and manages. You get DSPy's exact behaviour, prompts and results, and you never write Python.

It is not a reimplementation of DSPy, as [DSPy.rb](https://github.com/vicentereig/dspy.rb) is: it runs DSPy itself.

## How it works

The first call starts one Python process, from the environment `dspy-rb setup` built. For each call, Ruby sends the predictor and its inputs over a pipe; Python builds the DSPy predictor, runs it, and sends back the outputs along with every model call it made. Many Ruby threads can call at once, and Python runs up to `threads` calls in parallel. The process stops when your Ruby process exits, and each forked worker starts its own.

## Install

```ruby
gem "dspy-rb"
```

```bash
bundle install
bundle exec dspy-rb setup    # installs Python 3.12 and DSPy 3.5.0, every package pinned
bundle exec dspy-rb doctor   # checks the versions and makes a round trip to Python, with no model call
```

You don't need Python installed: `setup` brings its own, and never touches your system Python. In Docker, run `setup` at build time. The environment lives in `~/.cache/dspy-rb`; set `DSPY_RB_ENVIRONMENT` to put it elsewhere.

## Configure

```ruby
DSPyRb.configure do |c|
  c.lm = DSPyRb::LM["openai/gpt-4.1-mini", temperature: 1.0]
  c.env = { "OPENAI_API_KEY" => ENV.fetch("OPENAI_API_KEY") }
end
```

| Setting | What it does |
|---|---|
| `lm` | The model, in LiteLLM's `provider/model` form, with any of DSPy's LM options (`temperature`, `max_tokens`, `timeout`, ...). |
| `adapter` | How prompts are formatted: `DSPyRb::Adapter.chat`, `.json` or `.xml`. Leave it unset for DSPy's default. |
| `env` | API keys and other variables for Python. Python reads them once, as it starts; keys never travel in a request. |
| `threads` | How many calls Python runs at once. Default 8. |
| `grace` | Seconds that calls in flight get to finish at shutdown. Default 30. |
| `logging` | Whether DSPy logs to stderr, as it does by default. Set `false` to silence it. Python reads it once, as it starts. |

Python starts on the first call. Call `DSPyRb.start` to start it earlier, at boot for example.

## Signatures

A signature says what goes in and what comes out. Write it as a class, with types and descriptions:

```ruby
class TriageTicket < DSPyRb::Signature
  instructions "Classify the support ticket."
  input :ticket, String
  output :category, DSPyRb::Types::Literal["billing", "bug", "other"]
  output :urgent, DSPyRb::Types::Boolean, desc: "Needs a reply today"
end
```

Or as a string, when the fields are plain text: `"question -> answer"`.

Field types are `String`, `Integer`, `Float`, `Types::Boolean`, and `Types::List[...]`, `Types::Dict[key, value]`, `Types::Optional[...]` and `Types::Literal[...]` of them.

## Predictors

`Predict` asks the model for the outputs directly. `ChainOfThought` has the model reason before it answers, and returns that as a `reasoning` output.

```ruby
triage = DSPyRb::Predict[TriageTicket]
result = triage.call(ticket: "The export button crashes the app.")

result.category      # => "bug"
result[:category]    # the same, as DSPy's result["category"]

DSPyRb::Predict[TriageTicket, instructions: "Classify tickets for the billing team."]   # replaces the instructions
```

Make predictors, LMs and examples with `[]`, as shown: `new` takes their stored form, not DSPy's arguments.

## Programs

A program is a `DSPyRb::Module`. Hold predictors in instance variables, and call them in `forward`:

```ruby
class Answer < DSPyRb::Module
  def initialize
    super
    @answer = DSPyRb::ChainOfThought["question -> answer"]
  end

  def forward(question:) = @answer.call(question:)
end

Answer.new.call(question: "Who wrote Hamlet?").answer
```

To use a different model, adapter or listener for one block:

```ruby
DSPyRb.context(lm: DSPyRb::LM["openai/gpt-4.1"]) do
  Answer.new.call(question: "Who wrote Hamlet?")
end
```

A setting left out keeps the outer one, so an inner block cannot set the LM or adapter back to none.

## Examples and demos

An `Example` is a row of data, as in DSPy. Give a predictor some as demos to show the model:

```ruby
example = DSPyRb::Example[question: "What is 2+2?", answer: "4"].with_inputs(:question)
example[:question]   # => "What is 2+2?"

answer = DSPyRb::Predict["question -> answer", demos: [example]]
Answer.new.with_demos("answer.predict" => [example])   # a copy, demos set by predictor name
```

## Tools and ReAct

`ReAct` is DSPy's agent: the model calls your tools, reads what they return, and ends by calling `submit` with the outputs. A tool is a Ruby class: declare its arguments, typed as a signature's fields are, and do its work in `call`, which takes each of them as a keyword.

```ruby
class SearchDocs < DSPyRb::Tool
  desc "Search the product documentation."
  arg :query, String
  arg :limit, Integer, default: 5, desc: "how many passages"

  def call(query:, limit:) = Docs.search(query).first(limit)
end

agent = DSPyRb::ReAct["question -> answer", tools: [SearchDocs.new], max_iters: 4]
result = agent.call(question: "How do I export a report?")

result.answer
result.termination_reason   # => "submit"
result.history["messages"]  # each turn, as DSPy's History holds it
```

A default lives in `arg` alone: `call` takes every argument as a required keyword, and the gem fills in each default the model leaves out. A tool is named after its class in snake case (`search_docs`); `tool_name "..."` names it otherwise. `SearchDocs.new.args` gives the JSON schema DSPy shows the model.

A tool that needs other objects takes them as it is made:

```ruby
class SearchIndex < DSPyRb::Tool
  extend Dry::Initializer

  option :index

  desc "Search the product documentation."
  arg :query, String

  def call(query:) = index.search(query)
end

DSPyRb::ReAct["question -> answer", tools: [SearchIndex.new(index: Docs.index)]]
```

`call` returns what JSON carries (text, numbers, `true`, `false`, `nil`, and Arrays and Hashes of them) or a `DSPyRb::Prediction`; anything else, a Symbol among them, reaches the model as an error. A tool that raises shows the model its error and traceback, as in Python, and the agent goes on; an `Interrupt`, a host's stop or a killed thread ends the agent instead. Under `Evaluate`, a tool is called from several threads at once.

## Evaluate

`Evaluate` scores a program on a devset of examples with your metric, as DSPy's `Evaluate` does: DSPy runs the program on each example, several at once, and calls your Ruby metric with the example and the prediction. The program is a predictor, a `ReAct` among them, or your own `DSPyRb::Module`. It returns DSPy's score, a percentage, and each example with its prediction and score.

```ruby
devset = [DSPyRb::Example[question: "What is 2+2?", answer: "4"].with_inputs(:question)]
exact = ->(example, prediction) { example[:answer] == prediction.answer }

result = DSPyRb::Evaluate[devset:, metric: exact, num_threads: 8].call(DSPyRb::Predict["question -> answer"])
result.score                                       # => 100.0
example, prediction, score = result.results.first
result.spend.calls                                 # every model call, your metric's own included
```

DSPy's own metrics run in Python, by DSPy's names: `DSPyRb::Metric.answer_exact_match`, `.answer_passage_match`, `.semantic_f1`, `.complete_and_grounded` and `.gsm8k_metric`. Pass one as `metric:`, or score one example with it: `DSPyRb::Metric.semantic_f1.call(example, prediction).score`.

DSPy calls your metric on up to `num_threads` examples at once, each on a thread of its own, so keep any state it shares thread-safe. A metric returns `true` or `false`, a number, or a `DSPyRb::Prediction` with a `score`. One that raises scores that example `failure_score` (0 unless you set it), but after `max_errors` failures (10 unless you set it) the whole evaluate stops and raises. Options given to `call` (`num_threads:`, `display_progress:`, ...) apply to that call only. As in Python, DSPy logs the average and each failed row to stderr.

## Tuning

An optimizer needs to read and replace each predictor's instructions and demos. A program names its predictors by where it holds them, as DSPy does:

```ruby
program = Answer.new
program.named_predictors                                  # => [["answer.predict", #<DSPyRb::ChainOfThought ...>]]
program.instructions                                      # => { "answer.predict" => "Given the fields `question`, ..." }
program.with_instructions("answer.predict" => "Answer in one word.")   # a copy with new instructions
```

Copies made by `with_instructions` and `with_demos` share every instance variable that isn't a predictor (a cache, a log), so keep those free of per-trial state.

## Usage and cost

Each prediction carries what it spent in `spend`, and so does each error from a request that made model calls:

- `calls`: each model call, with its model, messages, usage and duration.
- `unrecorded`: calls Python made but couldn't record. Normally 0; when it isn't, the real spend is more than `calls` shows.
- `running`: calls still running when the reply came back. They finish and are billed, and each reaches your listener as it ends, unless Python cannot record it.

A program's `spend` adds up its predictors'. To see each call as it finishes:

```ruby
DSPyRb.context(on_call: ->(call) { puts call.usage }) do
  Answer.new.call(question: "Who wrote Hamlet?")
end
```

Listeners run as calls arrive, on several threads at once. A listener that raises cancels its request.

## Errors

Every error is a `DSPyRb::Error`:

| Error | Means |
|---|---|
| `SetupError` | The Python environment is missing or doesn't match the gem. Run `dspy-rb setup`. |
| `DSPyError` | DSPy or the provider raised. Subclasses keep DSPy's names, such as `LMRateLimitError`, `LMAuthError` and `ContextWindowExceededError`; `retryable` says whether trying again may help. |
| `Refused` | Python refused the request, and nothing ran. |
| `Unavailable` | The Python process was lost or stopped answering. The next call starts a new one. |
| `Cancelled` | A request made from inside a tool or metric, after the request around it had already stopped. |

## Good to know

- A Ruby timeout cancels the request, but a model call already running still finishes and is billed. Give the LM a `timeout:` to limit a single call.
- Jobs on a thread pool keep your settings if you wrap them in `DSPyRb.capture { ... }`.
- When a host stops a run, it unwinds your code with `throw`: `ensure` blocks run, `rescue` blocks don't, and a Rails transaction it leaves is committed, not rolled back. Keep model calls out of transactions, or roll back in an `ensure`.
- On a host, a stop raised by an LM's own callback, or by one added during a request, keeps one of the host's model-call permits until the host restarts. A call that finds no permit free within the host's deadline fails with `NoPermit`.
- The Python process uses about 250 MB of memory.

## Requirements

- Ruby 3.2 or later
- macOS or Linux, on arm64 or x86_64
- DSPy 3.5.0 on Python 3.12, which `dspy-rb setup` installs

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md).

## License

MIT
