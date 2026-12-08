# Ruby on DSPy

Build LLM apps, agents and evals in Ruby with DSPy.

> **Under active development.** Until 1.0, a minor release may change the API. The [CHANGELOG](CHANGELOG.md) says what changed and what to do.

[DSPy](https://dspy.ai) is a Python library for programming language models: you declare what a task takes in and gives back, and DSPy writes the prompt, calls the model and reads the reply back as typed values.

Ruby on DSPy runs DSPy from Ruby. The gem installs DSPy and runs it in a Python process of its own, so you write only Ruby. The gem is `ruby-on-dspy`, and its module is `DSPyRb`. It's not [DSPy.rb](https://github.com/vicentereig/dspy.rb), a separate project that rewrites DSPy in Ruby.

**[Read the docs](https://ruby-on-dspy.ralak.co)**, or start with the [Helpdesk tutorial](https://ruby-on-dspy.ralak.co/helpdesk/new-rails-app), which builds a Rails app chapter by chapter.

## A first look

Say your app receives support tickets, and you want a model to label each one with a category and whether it's urgent:

```ruby
require "ruby-on-dspy"

DSPyRb.configure do |config|
  config.lm = DSPyRb::LM["openai/gpt-6-luna", reasoning_effort: "none"]
end

# Labels a support ticket with a category and an urgent flag.
class TriageTicket < DSPyRb::Signature
  CATEGORIES = %w[billing shipping returns account bug other].freeze

  instructions "Triage a customer's support ticket for the support team."

  input :subject, String
  input :body, String

  output :category, DSPyRb::Types::Literal[*CATEGORIES]
  output :urgent, DSPyRb::Types::Boolean
end

triage = DSPyRb::Predict[TriageTicket]
result = triage.call(
  subject: "Export is broken",
  body: "The export button crashes the app."
)

puts result.category
puts result.urgent
```

It prints the model's labels:

```text
bug
true
```

`DSPyRb::LM[...]` names the language model DSPy calls, as `provider/model`. `config.lm` makes it the model every call uses.

A signature declares a task by its inputs and outputs. Each output has a type, which tells DSPy what to ask the model for and how to read its reply. The types are `String`, `Integer`, `Float`, `DSPyRb::Types::Boolean`, and `Types::List`, `Types::Dict`, `Types::Optional` and `Types::Literal` of them. `Types::Noul`, `Types::Score` and `Types::Choice` are DSPy's decision types, which pick the answer from how likely the model finds each one. DSPy marks them experimental, so they may change.

`DSPyRb::Predict[signature]` makes a predictor, which runs the signature: its `call` takes the inputs as keywords and asks the model. `call` returns a prediction, with a reader for each output. There's no prompt in the code. DSPy writes it from the signature.

## Install

You need Ruby 3.3.1 or later, on macOS or on Linux with glibc, such as Debian or Ubuntu, and an API key for your model's provider. Alpine and Windows don't work. You don't need Python: the gem installs its own.

```ruby
gem "ruby-on-dspy"
```

```bash
bundle install
bundle exec ruby-on-dspy setup    # installs Python 3.12 and DSPy, every package pinned
bundle exec ruby-on-dspy doctor   # checks the install, without calling a model
```

Run `setup` again after you update the gem.

Keys stay in the environment, such as `OPENAI_API_KEY`, or in `config.env` for keys kept elsewhere, such as [Rails credentials](https://ruby-on-dspy.ralak.co/helpdesk/new-rails-app#4-the-model-and-your-key). `api_key:` is refused. Pass no credential as an LM option, since it travels with the LM's settings.

Installation also covers [starting DSPy with your app](https://ruby-on-dspy.ralak.co/installation#start-dspy-with-your-app) and [Docker images](https://ruby-on-dspy.ralak.co/installation#ship-dspy-in-a-docker-image).

## Programs

Predictors can be composed into bigger modules, called programs. A program is a `DSPyRb::Module`: it holds its predictors in instance variables and calls them in `forward`, which returns a prediction. `ChainOfThought` has the model reason before it answers.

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

A signature can also be a string of names alone, such as `"question -> answer"`, when a task needs no types. To use another model for one block, wrap it in `DSPyRb.context(lm: ...)`.

To give a predictor the earlier turns of a conversation, declare `input :history, DSPyRb::Types::History` and pass `history: DSPyRb::History[messages: [{ question: "Hi", answer: "Hello!" }]]`, each turn keyed by the signature's own fields. The messages are frozen, so build the next turn as `DSPyRb::History[messages: [*history.messages, turn]]`. A ReAct keeps the name `history` for itself.

## Tools and agents

A tool is a function the model can ask DSPy to run. `ReAct` is DSPy's agent: the model asks for tools, turn by turn, until it can answer. A tool is a `DSPyRb::Tool` subclass: `desc` tells the model what it does, each `arg` declares a typed argument, and `call` does the work.

```ruby
class SearchDocs < DSPyRb::Tool
  desc "Search the product documentation."
  arg :query, String

  def call(query:)
    Docs.search(query).first(5).map(&:text)
  end
end

agent = DSPyRb::ReAct["question -> answer", tools: [SearchDocs.new], max_iters: 4]
agent.call(question: "How do I export a report?").answer
```

`max_iters` caps the turns. `call` returns strings, numbers, booleans, `nil`, images, audio and files, arrays and hashes of them, or a `DSPyRb::Prediction`; anything else reaches the model as an error. When a tool raises, the model sees the error and the agent goes on.

## Images, audio and files

Type an input `DSPyRb::Types::Image`, `Types::Audio` or `Types::File`, and pass a value DSPy makes: `DSPyRb::Image.from_path("photo.png")`, `DSPyRb::Image["https://..."]`, `DSPyRb::Audio.from_array(samples, sampling_rate: 16_000)` or `DSPyRb::Types::File.from_path("contract.pdf")`.

- Each value is made in DSPy when you build it, which starts DSPy, so build it where you call, not when your app loads.
- A value made from a file, bytes or samples holds its bytes, so don't save or log it whole; `DSPyRb::Image[url]` holds the URL and downloads nothing. `image.to_blob` and `image.media_type` give the bytes to a Ruby image library.
- `from_url` downloads the file with no check of the host, as DSPy's does, so give it only URLs you trust.
- Examples and demos hold them too, and `save` and `load` keep them. `load` sends a file's image URLs and file ids as DSPy does, so load only files you trust.
- DSPy never converts an input to its field's type: a data-URI String, a Hash or a path given to an image input goes to the model as text, with a "Type mismatch" warning in which the gem shows the value shortened, never whole.

## Evaluate

Before you change a prompt or a model, measure. `Evaluate` runs a program over examples with your metric and gives the score:

```ruby
def exact(example, prediction, trace = nil)
  example.answer == prediction.answer
end

devset = [DSPyRb::Example[question: "What is 2+2?", answer: "4"].with_inputs(:question)]

DSPyRb::Evaluate[devset:, metric: method(:exact)].call(Answer.new).score # => 100.0
```

DSPy passes a metric a `trace` while it tunes a program, hence `trace = nil`. DSPy's own metrics are on `DSPyRb::Metric`, such as `DSPyRb::Metric.semantic_f1`. DSPy's datasets load with `DSPyRb::Dataset`, and your CSV or JSON files with `DSPyRb::DataLoader`. Every loader but `Dataset.colors` needs `bundle exec ruby-on-dspy setup --with data`.

## Optimizers

DSPy's optimizers tune a program's instructions and its demos, the worked examples shown to the model, against your examples and metric. `compile` takes a `trainset`, an array of Examples like `devset`, and returns a tuned copy; your program is unchanged.

```ruby
compiled = DSPyRb::BootstrapFewShot[metric: method(:exact)].compile(Answer.new, trainset:)
compiled.save("answer.json")      # DSPy's own JSON file
Answer.new.load("answer.json")    # later, in production
```

The gem has eight of DSPy's optimizers:

- `LabeledFewShot` gives each predictor labelled examples as demos.
- `BootstrapFewShot` keeps the runs your metric passes as demos.
- `BootstrapFewShotWithRandomSearch` and `BootstrapFewShotWithOptuna` try several sets of demos and keep the best.
- `MIPROv2` proposes instructions, then picks instructions and demos by trials.
- `GEPA` rewrites instructions from your metric's feedback. Its metric takes five arguments and returns a score, or `DSPyRb::Prediction[score:, feedback:]`.
- `SIMBA` adds demos and rules from runs whose scores differ.
- `ReAnchor` fits each `Types::Boolean` or `Types::Noul` output's threshold, `Types::Score` output's cuts and `Types::Literal` or `Types::Choice` output's weights to your metric. DSPy marks it experimental, so it may change.

MIPROv2 and SIMBA send your program's Ruby source to the model that proposes, as DSPy sends a Python program's. Some key-like text is hidden, not all, so keep keys out of your source. `program_aware_proposer: false` keeps it out of MIPROv2; SIMBA always sends it.

## Cost

Every prediction carries its `spend`: each model call, with its model, tokens, cost and duration. A program's `spend` covers every model call made inside it, and `on_call:` runs a listener after each call:

```ruby
DSPyRb.context(on_call: ->(call) { Rails.logger.info(call.cost) }) do
  Answer.new.call(question: "Who wrote Hamlet?")
end
```

`cost` is DSPy's estimate in US dollars, and `nil` means unknown, never free. A call answered from DSPy's cache (`cache_hit`) shows the cost it repeats, though nothing was billed, and an error carries its `spend` too. A call's `adaptations` list what went out other than asked, such as a `max_tokens` DSPy filled in or a setting the gem left out, and are `nil` when nothing did. To cap what a job may spend, a gate, `before_call:`, sees each call before it's sent and can refuse it. [Hooks around model calls](https://ruby-on-dspy.ralak.co/production/hooks) shows budgets, logging and request state.

Prices come from the list DSPy ships, so a model newer than it may have none, such as Claude Fable 5.2. To use another list, name it in `config.env`:

```ruby
config.env = {
  "LITELLM_LOCAL_MODEL_COST_MAP" => "False",
  "LITELLM_MODEL_COST_MAP_URL" => "file:///path/to/prices.json"
}
```

- DSPy reads the list once, as it starts. Without the URL, it fetches LiteLLM's current list.
- DSPy keeps its own list if yours names fewer than half as many models, so add to a full copy.
- The list also tells DSPy what each model supports, so a new one can change the requests it sends.
- To price Claude Fable 5.2, copy the whole `claude-opus-5-5` entry in your list as `claude-fable-5-2`, and set its `input_cost_per_token` to 0.000008, `output_cost_per_token` to 0.00004 and `cache_creation_input_token_cost` to 0.00001.

## Testing

`DSPyRb::DummyLM` is DSPy's own stand-in model. It returns the answers you give it, one per call, in order, and never calls a provider:

```ruby
DSPyRb.context(lm: DSPyRb::DummyLM[[{ category: "bug", urgent: true }]]) do
  triage.call(subject: "Export is broken", body: "The export button crashes the app.").category # => "bug"
end
```

`DummyLM` runs inside DSPy, so run `bundle exec ruby-on-dspy setup` in CI too.

## Good to know

- DSPy runs in one Python process, started on the first call. It uses about 100 MB on Linux, and about 300 MB for a provider DSPy reaches through LiteLLM, such as Bedrock or Vertex AI. Each forked worker starts its own.
- DSPy's cache keeps up to a million answers in memory as well as on disk, so the process grows a few KB with each new call. In a long-running app, set `config.cache = { memory_max_entries: 1_000 }` to keep it the same size; older repeats come from disk, which still grows to 30 GB unless `disk_size_limit_bytes:` says less.
- `config.cache` takes `dspy.configure_cache`'s keywords, read as DSPy starts, but not `restrict_pickle` or `safe_types`. A folder DSPy can't write leaves the cache in memory alone, with DSPy's warning. A keyword wins over `DSPY_CACHEDIR` or `DSPY_CACHE_LIMIT` in `config.env`. Keep the cache folder on each host's own disk: its workers can share it, other hosts can't. `cache: false` on an LM skips the cache.
- Reasoning models, such as gpt-5.x and gpt-6-luna at its default effort, take no `temperature` or 1.0, so a predictor with `n:` above 1 needs `temperature: 1.0`. On the Claude models DSPy's model list marks, such as Opus 4.8, Opus 5.5 and Sonnet 5.5, and Fable 5.2 once you add it (Cost), the gem leaves out a lower one, and `top_p` and `top_k`.
- A ReAct on Claude Opus 5.5 or Sonnet 5.5, or Fable 5.2 once you add it, whose turns run out ends at `max_iters`, the model choosing to call `submit`, since they refuse to be made to. On Fable 5.2, also give ReAct's LM `thinking: { type: "adaptive" }`, or it declines that last step.
- The gem changes a request only for Claude on Anthropic's API, where DSPy's model list says the model refuses it. A model the list lacks, such as Fable 5.2 until you add it (Cost), or an entry of your own without its `supports_` flags, is sent as DSPy makes it. For Claude on Bedrock, Vertex AI or Azure, pass `drop_params: true`; LiteLLM's changes there don't show in `adaptations`.
- Set `reasoning_effort:` on the LM so every step runs at one effort, but for the last step of a ReAct whose turns run out, which DSPy sends without one. Otherwise DSPy runs ChainOfThought and ReAct at `"low"`, and a Predict at the provider's default. On Claude, `"none"` sends no effort, so Opus 5.5, Sonnet 5.5 and Fable 5.2 still think, at the provider's default, and `"low"` is their least. On Sonnet 5.5, `thinking: { type: "between_tools" }` turns it off.
- A call's `settings` show the effort asked, `nil` when none was and the provider's default applied, and `adaptations` where it went out otherwise, such as `"none"` `dropped` on Anthropic's API for a model DSPy's model list says always thinks (Opus 5.5, Sonnet 5.5). Opus 5, Sonnet 5 and Haiku 5.5 may still think on `"none"`, with no entry. `usage.reasoning_tokens` counts the thinking billed; a message's `thinking` holds its text only when an effort was set.
- Many threads can call at once, `config.threads` of them, 8 by default. `Evaluate` runs your metric, tools and `forward` on several threads at once, so keep their shared state thread-safe. Wrap thread-pool jobs in `DSPyRb.capture { ... }` to keep your settings.
- The gem never cuts a long call. Limit one with the LM's `timeout:` and `num_retries:`.
- DSPy's errors keep DSPy's names, such as `DSPyRb::LMRateLimitError`, and `retryable` says whether a retry may help. `DSPyRb::Unavailable` means DSPy's process was lost; the next call starts it again.
- Some input names are DSPy's own and are refused, such as `config`, `demos` and `lm`. So is text holding DSPy's custom-type marker, `<<CUSTOM-TYPE-START-IDENTIFIER>>`.
- A list or Hash you change after giving it to a predictor shows in the trace as it ended, as in DSPy, so a demo can show a step what was added after it answered. Give each call `steps.dup` to keep each demo to what its step saw, and add with `<<` or `concat`, not `+=`.

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md).

## License

MIT. DSPy is MIT too.
