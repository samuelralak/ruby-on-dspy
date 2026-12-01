# Ruby on DSPy

Ruby bindings for [DSPy](https://dspy.ai).

> **Under active development.** Until 1.0, a minor release may change the API; the [CHANGELOG](CHANGELOG.md) says what changed and what to do.

Ruby on DSPy (`ruby-on-dspy`) gives you DSPy's API in Ruby. Signatures, predictors, programs, tools and evaluations are Ruby classes, and the real DSPy 3.5.0 runs them, so your programs get DSPy's own prompts, adapters and optimizers without leaving Ruby.

Unlike [DSPy.rb](https://github.com/vicentereig/dspy.rb), a Ruby reimplementation, it runs DSPy itself.

## How it works

`ruby-on-dspy setup` installs Python 3.12 and DSPy into a folder of their own (see Install); your system Python is never used. The first call starts one Python process. Each call goes to it over a pipe, DSPy runs it, and the outputs come back with every model call it made. Tools and metrics you write in Ruby are called back in Ruby. Many threads can call at once. The process stops when Ruby exits, and each forked worker starts its own.

## Install

```ruby
gem "ruby-on-dspy"
```

```bash
bundle install
bundle exec ruby-on-dspy setup    # installs DSPy, every package pinned
bundle exec ruby-on-dspy doctor   # checks the install, without calling a model
```

- Add `--with data` to `setup` for DSPy's datasets.
- The install lives in `~/.cache/ruby-on-dspy`, one environment for each installed copy of the gem. `setup` removes environments whose gem copy is gone. If the folder that held the copy is gone too (a removed Ruby or app), it keeps the environment and says so, for you to delete. To keep it elsewhere, set `RUBY_ON_DSPY_ENVIRONMENT` to a folder, both when you run `setup` and when your app runs.
- Docker is optional: ruby-on-dspy never needs it. In a Docker image, run `setup` while building, with `RUBY_ON_DSPY_ENVIRONMENT` set to a folder the final image keeps.

## Configure

```ruby
DSPyRb.configure do |c|
  c.lm = DSPyRb::LM["openai/gpt-4.1-mini", temperature: 1.0]
end
```

| Setting | What it does |
|---|---|
| `lm` | The model, as `provider/model`, with DSPy's LM options (`temperature`, `max_tokens`, `timeout`, ...). |
| `adapter` | How prompts are formatted: `DSPyRb::Adapter.chat`, `.json` or `.xml`. Unset, DSPy's default. |
| `env` | Keys and other variables for DSPy beyond the app's own environment, read when it starts. A key here or in the environment never travels with a call. |
| `threads` | How many calls run at once. Default 8. |
| `grace` | Seconds that running calls get to finish at shutdown. Default 30. |
| `logging` | `false` silences DSPy's logs, which are on by default. |
| `before_call` | A gate for model calls made where no context sets one, such as in a console or a rake task. Unset, none. |

A key under a variable of your own naming: `DSPyRb::LM["openai/gpt-4.1-mini", api_key_env: "TEAM_OPENAI_KEY"]`, with that variable in `env`. A credential passed as an LM option, such as `aws_secret_access_key:` or an `Authorization` header, travels with the LM's settings, so keep credentials in the environment.

A key in the app's environment, such as `OPENAI_API_KEY`, reaches DSPy as it is. `env` is for keys kept elsewhere, such as an app's encrypted credentials.

DSPy starts on the first call; `DSPyRb.start` starts it earlier, at boot for example. In a server that forks workers, call it in each worker after the fork, as in the server's worker-boot hook: each worker runs its own.

## Signatures

A signature declares a task's inputs and outputs:

```ruby
class TriageTicket < DSPyRb::Signature
  instructions "Classify the support ticket."
  input :ticket, String
  output :category, DSPyRb::Types::Literal["billing", "bug", "other"]
  output :urgent, DSPyRb::Types::Boolean, desc: "Needs a reply today"
end
```

For plain text fields, a string does: `"question -> answer"`.

Field types: `String`, `Integer`, `Float`, `Types::Boolean`, and `Types::List`, `Types::Dict`, `Types::Optional` and `Types::Literal` of them.

Some input names are DSPy's own call options and are refused: `config`, `demos`, `lm`, `signature` and `new_signature`, and for a ReAct `max_iters` and `history`. An input named `prediction` takes text or a Hash, but not one shaped as predicted outputs (`type: "content"` with a `content` key), which DSPy would take as the call's settings.

Text holding DSPy's custom-type markers (`<<CUSTOM-TYPE-START-IDENTIFIER>>`), which DSPy reserves for its own types, is refused before anything is sent. Remove the markers from the text.

## Predictors

`Predict` asks the model for the outputs. `ChainOfThought` has it reason first, and adds a `reasoning` output.

```ruby
triage = DSPyRb::Predict[TriageTicket]
result = triage.call(ticket: "The export button crashes the app.")

result.category      # => "bug"
result[:category]    # the same

DSPyRb::Predict[TriageTicket, instructions: "Classify tickets for the billing team."]
```

Build predictors, LMs and examples with `[]`, as shown.

## Programs

A program is a `DSPyRb::Module`: hold predictors in instance variables and call them in `forward`.

```ruby
class Answer < DSPyRb::Module
  def initialize
    super
    @answer = DSPyRb::ChainOfThought["question -> answer"]
  end

  def forward(question:)
    @answer.call(question:)
  end
end

Answer.new.call(question: "Who wrote Hamlet?").answer
```

Change the model, adapter or listener for one block. Settings you leave out keep the outer values.

```ruby
DSPyRb.context(lm: DSPyRb::LM["openai/gpt-4.1"]) do
  Answer.new.call(question: "Who wrote Hamlet?")
end
```

## Calling a model directly

`LM#call` sends a prompt as it is, as DSPy's `lm(prompt)` does, and returns the outputs, one per candidate:

```ruby
lm = DSPyRb::LM["openai/gpt-4.1-mini"]
lm.call("Say hello in French.")   # => ["Bonjour !"]
lm.call("Name a colour.", n: 2)   # => ["Teal", "Amber"]
```

- Options go to DSPy as given (`temperature:`, `max_tokens:`, `n:`, `cache:`, `timeout:`, ...). Keys belong in `config.env`; `api_key:` is refused.
- An output is text, or a Hash where DSPy returns one.
- No adapter formats the request. A `DummyLM`'s scripted answer is formatted by the adapter in force, as in DSPy.
- The outputs carry no `spend`. Watch the calls with `on_call`, or make them inside a program, whose `spend` counts them and any it could not record.

### Another answer to the same question

To get a different answer to the same input, as for "suggest another reply", copy the LM in force with a new `rollout_id`:

```ruby
lm = DSPyRb.lm.copy(rollout_id: attempt, temperature: 1.0)
DSPyRb.context(lm:) { Reply.new.call(ticket:) }
```

- `DSPyRb.lm` is the LM in force: the innermost context's, else `config.lm`, else `nil`. In code DSPy calls back, such as a `forward` under a compile, it's the LM DSPy has in force there.
- `DSPyRb.lm.kwargs` gives its default call options, as DSPy's `lm.kwargs`. Read `DSPyRb.lm.kwargs[:rollout_id]` in a listener to tell your attempts apart, or in a gate, which sees the LM each call goes to, such as the copy SIMBA gives each trial. It never reads the key, and a value that looks like one shows as `"[hidden]"`.
- The same `rollout_id` again is answered from DSPy's cache, with nothing billed, once the first call has finished, on the same machine. A new one is a new, billed call. Keep the temperature above 0.
- Two identical requests at the same moment are both sent, so guard a double click in your app: disable the button while it runs, or give the job a unique key in your queue.
- `copy` refuses `model:`, `api_key_env:`, `kwargs:` and every setting that changes the host or provider (`api_base:`, `custom_llm_provider:`, ...), so your key never goes anywhere else: for another model or host, make a new `DSPyRb::LM`. A `DummyLM` copy keeps its script, and a `DummyLM` never caches.

## Examples and demos

An `Example` is a row of data. Demos show the model worked examples.

```ruby
example = DSPyRb::Example[question: "What is 2+2?", answer: "4"].with_inputs(:question)
example[:question]   # => "What is 2+2?"

answer = DSPyRb::Predict["question -> answer", demos: [example]]
Answer.new.with_demos("answer.predict" => [example])   # a copy, demos set by predictor name
```

## Tools and ReAct

`ReAct` is DSPy's agent: the model calls your tools, then calls `submit` with the outputs. A tool is a Ruby class with typed arguments and a `call` that takes them as keywords.

```ruby
class SearchDocs < DSPyRb::Tool
  desc "Search the product documentation."
  arg :query, String
  arg :limit, Integer, default: 5, desc: "how many passages"

  def call(query:, limit:)
    Docs.search(query).first(limit)
  end
end

agent = DSPyRb::ReAct["question -> answer", tools: [SearchDocs.new], max_iters: 4]
result = agent.call(question: "How do I export a report?")

result.answer
result.termination_reason   # => "submit"
```

A tool result or error holding DSPy's custom-type markers reaches the model as a plain error, and the agent goes on.

A tool that needs other objects takes them when it's made:

```ruby
class SearchIndex < DSPyRb::Tool
  extend Dry::Initializer

  option :index

  desc "Search the product documentation."
  arg :query, String

  def call(query:)
    index.search(query)
  end
end

DSPyRb::ReAct["question -> answer", tools: [SearchIndex.new(index: Docs.index)]]
```

- Defaults live in `arg` only. `call` takes every argument as a required keyword, and any the model leaves out arrive with their defaults.
- Arguments and signature fields can't be reserved words such as `from` or `class`.
- A tool is named after its class in snake case (`search_docs`); `tool_name "..."` changes it.
- `call` returns strings, numbers, booleans, `nil`, arrays and hashes of them, or a `DSPyRb::Prediction`. Anything else reaches the model as an error.
- When a tool raises, the model sees the error and the agent goes on. An `Interrupt`, a stop or a killed thread ends the agent.
- Under `Evaluate`, a tool can run on several threads at once.

## Evaluate

`Evaluate` scores a program on a devset with your metric. The program can be a predictor, a `ReAct` or your own `DSPyRb::Module`.

```ruby
devset = [DSPyRb::Example[question: "What is 2+2?", answer: "4"].with_inputs(:question)]
exact = ->(example, prediction) { example[:answer] == prediction.answer }

result = DSPyRb::Evaluate[devset:, metric: exact, num_threads: 8].call(DSPyRb::Predict["question -> answer"])
result.score                                       # => 100.0
example, prediction, score = result.results.first
result.spend.calls                                 # every model call, your metric's included
```

- A metric returns `true` or `false`, a number, or a `Prediction` with a `score`. It runs on up to `num_threads` threads at once, so keep any shared state thread-safe.
- A metric that raises scores `failure_score` (default 0). After `max_errors` failures (default 10), the evaluate stops and raises.
- Options passed to `call` apply to that call only.
- DSPy's built-in metrics: `DSPyRb::Metric.answer_exact_match`, `.answer_passage_match`, `.semantic_f1`, `.complete_and_grounded`, `.gsm8k_metric`, and `.math_metric` with the data group. Pass one as `metric:`, or score one example: `DSPyRb::Metric.semantic_f1.call(example, prediction).score`.

## Datasets

DSPy's datasets and `DataLoader` return Examples. Most need `setup --with data`, and raise `DSPyRb::Refused` without it; `Dataset.colors`, `DataLoader.sample`, `train_test_split` and `PythonRandom` work either way.

```ruby
hotpot = DSPyRb::Dataset.hot_pot_qa(train_seed: 1, train_size: 20, eval_seed: 2023, dev_size: 50, test_size: 0)
hotpot.train.first[:question]

tickets = DSPyRb::DataLoader.from_csv("tickets.csv", input_keys: [:ticket])
split = DSPyRb::DataLoader.train_test_split(tickets, train_size: 0.8, random_state: 0)
split[:train]

DSPyRb::PythonRandom[0].shuffle(tickets)
```

- `Dataset.gsm8k`, `.math(subset:)` and `.colors` load DSPy's other datasets, with DSPy's options and defaults; a misspelled option raises. Reading a split a dataset doesn't have raises `DSPyRb::DSPyError`.
- `DataLoader` also reads `from_json`, `from_parquet` and `from_huggingface`. Without `split:`, `from_huggingface` returns every split, keyed by name (`[:train]`).
- To shuffle or sample exactly as DSPy's examples do, use `DSPyRb::PythonRandom[seed]`, not Ruby's `shuffle`. Each call starts from the seed, so it repeats. `DataLoader.sample` draws from DSPy's shared random; to repeat a sample, use `PythonRandom`.
- A loaded column that an `Example` reader would hide (`class`, `values`, `keys`, `size` and the like) raises; leave it out with `fields:`.
- Downloads go to the Hugging Face cache. In `config.env`, set `HF_HOME` to move it, or `HF_HUB_OFFLINE` to work offline.

## Tuning

An optimizer reads and replaces each predictor's instructions and demos, by name:

```ruby
program = Answer.new
program.named_predictors                                  # => [["answer.predict", #<DSPyRb::ChainOfThought ...>]]
program.instructions                                      # => { "answer.predict" => "Given the fields `question`, ..." }
program.with_instructions("answer.predict" => "Answer in one word.")   # a copy with new instructions
```

Copies share every instance variable that isn't a predictor (a cache, a log), so keep per-trial state out of them.

DSPy's optimizers compile a program for you. `LabeledFewShot` gives each predictor `k` labelled examples as demos:

```ruby
compiled = DSPyRb::LabeledFewShot[k: 4].compile(Answer.new, trainset:)
compiled.demos   # => { "answer.predict" => [...] }
```

`compile` returns a copy; your program is unchanged. `sample: false` takes the first `k` instead of DSPy's fixed draw of `k`.

`BootstrapFewShot` runs a teacher over the trainset and keeps the runs your metric passes as demos:

```ruby
def exact(example, prediction, trace = nil)
  example.answer == prediction.answer
end

optimizer = DSPyRb::BootstrapFewShot[metric: method(:exact), max_rounds: 2]
compiled = optimizer.compile(Answer.new, trainset:, teacher: Answer.new)
```

The teacher is the program itself unless you give one. DSPy passes the metric a `trace` while it bootstraps, so give it `trace = nil`. Every call the compile makes reaches your gates and listeners.

`GEPA` rewrites each predictor's instructions from your metric's feedback. Its metric takes five arguments, and returns a score, or a score with feedback when GEPA names the predictor it asks about:

```ruby
def feedback(example, prediction, trace = nil, pred_name = nil, pred_trace = nil)
  score = example.answer == prediction.answer ? 1.0 : 0.0
  pred_name ? DSPyRb::Prediction[score:, feedback: "The answer is #{example.answer}."] : score
end

reflection_lm = DSPyRb::LM["openai/gpt-5", temperature: 1.0]
optimizer = DSPyRb::GEPA[metric: method(:feedback), auto: "light", reflection_lm:, track_stats: true]
compiled = optimizer.compile(Answer.new, trainset:, valset:)
compiled.detailed_results[:best_idx]   # => 0
```

`detailed_results` is DSPy's `to_dict()`, frozen, with DSPy's names; keys inside are text, so validation row 0 is `"0"`. Copies carry it, as in DSPy, and `save` doesn't write it. DSPy checks GEPA's options when you compile, such as its one budget and its `reflection_lm`, whose calls reach your gates and listeners. `log_dir:` keeps the run in a folder a later compile resumes from; GEPA reads back a pickle there, so give it a folder only your app writes.

`MIPROv2` proposes instructions, then picks each predictor's instructions and demos by trials your metric scores. `BootstrapFewShotWithOptuna` picks among bootstrapped demos the same way:

```ruby
compiled = DSPyRb::MIPROv2[metric: method(:exact), auto: "light"].compile(Answer.new, trainset:)
picked = DSPyRb::BootstrapFewShotWithOptuna[metric: method(:exact)].compile(Answer.new, trainset:, max_demos: 2)
```

To set MIPROv2's budgets yourself, give `auto: nil` and `num_candidates:`, and `num_trials:` to `compile`. MIPROv2 sends your program's Ruby source to the model that proposes instructions, as DSPy sends a Python program's: your `DSPyRb::Module` classes and the signature classes they use. A string given to a name such as `api_key`, and text that starts like a key, such as `sk-`, show as `[hidden]`; any other key is sent as written, so keep keys out of your source. `program_aware_proposer: false` keeps the source out.

`BootstrapFewShotWithRandomSearch` bootstraps several sets of demos and keeps the one that scores best on the valset. `SIMBA` adds demos, and rules its prompt model writes from runs whose scores differ:

```ruby
searched = DSPyRb::BootstrapFewShotWithRandomSearch[metric: method(:exact)].compile(Answer.new, trainset:, valset:)
reflected = DSPyRb::SIMBA[metric: method(:exact)].compile(Answer.new, trainset:)
```

SIMBA sends your Module's Ruby source to its prompt model with each rule, as DSPy sends a Python program's: the text MIPROv2 sends, with key-like text shown as `[hidden]`. No option keeps it out; `program_aware_proposer:` is MIPROv2's alone. Its metric gets `nil` for a run that raised.

Save what a compile gave as DSPy's own JSON file, and load it into a fresh program later:

```ruby
compiled.save("answer.json")
Answer.new.load("answer.json")   # in place, as in DSPy; it returns the program
```

A predictor's `load` returns a copy. The path, a String or a Pathname, ends in `.json` in a folder that exists; pickles are never read or written.

## Usage and cost

Every prediction carries its `spend`, and so does every error from a request that made model calls, except your listener's own:

- `calls`: each model call, with its model, messages, usage, cost and duration. `cost` is DSPy's estimate in US dollars. `nil` means unknown, never free, and `cost_details` says why. A call served from DSPy's cache (`cache_hit`) shows the cost of the call it repeats, though nothing was billed.
- `unrecorded`: calls sent but not recorded, which only a fault in the gem causes. Normally 0; otherwise the real spend may be higher than `calls` shows.
- `running`: calls still running at the reply. They go on, are billed, and reach your listener as they end, for up to an hour.

Prices come from the list DSPy ships, so a model newer than it may have none. To use another list, name it in `config.env`:

```ruby
c.env = {
  "LITELLM_LOCAL_MODEL_COST_MAP" => "False",
  "LITELLM_MODEL_COST_MAP_URL" => "file:///path/to/prices.json"
}
```

- DSPy reads the list once, as it starts. Without the URL, it fetches LiteLLM's current list.
- DSPy keeps its own list if yours names fewer than half as many models, so add to a full copy.
- The list also tells DSPy what each model supports, so a new one can change the requests it sends.

A program's `spend` adds up every model call made inside it. To watch calls as they finish:

```ruby
DSPyRb.context(on_call: ->(call) { puts call.usage }) do
  Answer.new.call(question: "Who wrote Hamlet?")
end
```

Listeners can run on several threads at once. Each takes every call, outermost first. One that raises stops the whole call it was made under at once, an evaluate or a compile included; once every listener has taken that call, that call raises the first error. Calls already sent still finish and are billed; a gate stops a call before it is sent.

### Budgets: gates

A gate sees each model call before it is sent, and refuses it by raising. With a listener, it keeps a hard budget:

```ruby
budget = JobBudget.new(limit: BigDecimal("0.50")) # your own counter: reserve, settle, left

DSPyRb.context(before_call: ->(pending) { budget.reserve(pending) }, # raises JobBudget::Exceeded when it won't fit
               on_call: ->(call) { budget.settle(call) }) do
  Answer.new.call(question: "Who wrote Hamlet?")
end
```

- Reserve an estimate for each call the gate lets through, and settle it with the real cost in the listener. Calls run at once, so a gate that only checks what is left can let several through together and overshoot. A `nil` cost means unknown, never free: settle it at the estimate.
- A call DSPy answers from its cache has `cache_hit` true and shows the cost of the call it repeats, though nothing was billed: settle it at zero. A repeat still passes the gate, which runs before the cache is read.

- A gate answers at once, from what your app already holds. It never waits: to wait for budget, reserve it before the work, or refuse and retry later from your job queue.
- A refusal stops the whole call, as a listener's raise does, and nothing more is sent: calls already sent still finish and reach your listeners. A gate that takes longer than 60 s refuses its call.
- `pending.id` is the `id` of the `call` your listeners get. A call that never went, refused or overtaken by a stop, reaches them once with `outcome` `"unsent"` and `cost` `0.0`, since nothing was billed, at times just after the call returns: its reservation is released there.
- Expire each reservation an hour after the work ends, longer if it raised while a call was running: the gem follows a running call for up to an hour past its reply, and a few cases never report back, such as a lost DSPy process or a gate that never returns.
- Gates stack, outermost first. `config.before_call` is the gate where no context sets one; make it refuse to keep calls from running unbudgeted.

### Your request's state: `around:`

Tools, metrics, a program's `forward`, gates and listeners called off your thread run on the gem's threads. They see your `Fiber[]` values; for anything else, such as `Current` attributes, wrap them with `around:`:

```ruby
DSPyRb.context(around: ->(&run) { Current.set(tenant:) { run.call } }) do
  agent.call(question: "Where is my order?")
end
```

Hooks stack, outermost first, and each must run its block exactly once. Around tools, metrics and `forward`, a hook is plain Ruby: it may rescue an error and return a fallback. It can't hide a gate's refusal or a listener's raise: the call is still refused or stopped.

## Errors

Every error the gem raises is a `DSPyRb::Error`, and a wrong argument raises one that names it, such as `DSPyRb::Evaluate takes no num_thread`. Ruby's own errors stay as they are: `ArgumentError` for a misspelled keyword or a wrong number of arguments, `KeyError` for `fetch` of a missing field, and `NoMethodError` for an unknown one.

| Error | Means |
|---|---|
| `SetupError` | The install is missing or doesn't match the gem. Run `ruby-on-dspy setup`. |
| `DSPyError` | DSPy or the provider raised. Subclasses keep DSPy's names (`LMRateLimitError`, `LMAuthError`, `ContextWindowExceededError`, ...); `retryable` says whether a retry may help. |
| `Refused` | DSPy refused the request; nothing ran. |
| `StateError` | DSPy gave state your program can't hold, from a compile or a saved file. Nothing is applied; `spend` says what a compile cost. |
| `Unavailable` | DSPy's process was lost, or froze (wrote nothing for 30 s during a request); it is started again on the next call. Also raised when no thread comes free within an hour. |
| `Cancelled` | A request made from a tool or metric after the request around it had stopped. |

## Testing

`DSPyRb::DummyLM` is DSPy's own test model. It answers from a script, with no key, no network and no price:

```ruby
lm = DSPyRb::DummyLM[[{ category: "bug", urgent: true }]]

DSPyRb.context(lm:) do
  DSPyRb::Predict[TriageTicket].call(ticket: "The export button crashes the app.").category   # => "bug"
end
```

- A list's answers are used in order, one per model call. Keyed by text, an answer goes to the call whose last message holds its key, the first in the order given: `DSPyRb::DummyLM[{ "crashes" => { category: "bug", urgent: true } }]`. DSPy looks only at the last message, its own words in it included, so key by text your input there holds; an earlier message, such as a tool's result, isn't searched. Calls made on several threads take their answers by text.
- An answer names the fields DSPy asks for. `ChainOfThought` reads its reasoning from `plan`, or from `reasoning` with `reasoning: :written`. Each `ReAct` turn is `next_thought` and `tool_calls`, the last calling `submit`.
- Out of answers, DSPy answers `answer: "No more responses"`, and a predictor with other fields raises `DSPyRb::AdapterParseError`. A reply that fails to parse uses two answers.
- `config.lm` and `DSPyRb.context(lm:)` take it as they take an `LM`. Its calls are in `spend`, with model `dummy`, 0 tokens and no price.

## Good to know

- The gem never cuts a long call: it waits as long as DSPy does, a provider's `Retry-After` included. To limit one, set the LM's `timeout:` and `num_retries:`. A Ruby timeout cancels the request, but a model call already running finishes and is billed.
- Wrap thread-pool jobs in `DSPyRb.capture { ... }` to keep your settings.
- Calls to an embedding model are not counted in `spend`.
- DSPy's process uses about 250 MB of memory.

## Requirements

- Ruby 3.3.1 or later
- macOS or Linux, on arm64 or x86_64

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md).

## License

MIT
