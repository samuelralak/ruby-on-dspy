# Ruby on DSPy

Ruby bindings for [DSPy](https://dspy.ai).

Ruby on DSPy (`dspy-rb`) gives you DSPy's API in Ruby: signatures, predictors and modules are Ruby classes. When you call one, the real DSPy 3.5.0 runs it, in a Python process the gem installs and manages. You get DSPy's exact behaviour, prompts and results, and you never write Python.

It is not a reimplementation of DSPy, as [DSPy.rb](https://github.com/vicentereig/dspy.rb) is: it runs DSPy itself.

## Install

```ruby
gem "dspy-rb"
```

```bash
bundle install
bundle exec dspy-rb setup    # installs Python 3.12 and DSPy, pinned
bundle exec dspy-rb doctor   # checks the setup
```

You don't need Python installed. In Docker, run `setup` at build time. The environment lives in `~/.cache/dspy-rb`; set `DSPY_RB_ENVIRONMENT` to put it elsewhere.

## Quick start

```ruby
DSPyRb.configure do |c|
  c.lm = DSPyRb::LM["openai/gpt-4.1-mini"]
  c.env = { "OPENAI_API_KEY" => ENV.fetch("OPENAI_API_KEY") }
end

class TriageTicket < DSPyRb::Signature
  instructions "Classify the support ticket."
  input :ticket, String
  output :category, DSPyRb::Types::Literal["billing", "bug", "other"]
end

result = DSPyRb::Predict[TriageTicket].call(ticket: "The export button crashes the app.")
result.category # => "bug"
```

## Programs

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

Use a different model for one block:

```ruby
DSPyRb.context(lm: DSPyRb::LM["openai/gpt-4.1"]) do
  Answer.new.call(question: "Who wrote Hamlet?")
end
```

## Examples and demos

An `Example` is a row of data, as in DSPy. Give a predictor some as demos to show the model:

```ruby
example = DSPyRb::Example[question: "What is 2+2?", answer: "4"].with_inputs(:question)
example[:question]   # => "What is 2+2?"

answer = DSPyRb::Predict["question -> answer", demos: [example]]
Answer.new.with_demos("answer.predict" => [example])   # a copy, demos set by predictor name
```

## Usage and cost

Each prediction carries what it spent, and so does each error from a request that made model calls:

```ruby
result.spend.calls.each { |call| puts call.usage }
```

To see each call as it finishes:

```ruby
DSPyRb.context(on_call: ->(call) { puts call.usage }) do
  Answer.new.call(question: "Who wrote Hamlet?")
end
```

## Good to know

- A Ruby timeout cancels the request, but a model call already running still finishes and is billed. Give the LM a `timeout:` to limit a single call.
- Jobs on a thread pool keep your settings if you wrap them in `DSPyRb.capture { ... }`.
- When a host (such as Smith) stops a run, it unwinds your code with `throw`: `ensure` blocks run, `rescue` blocks don't, and a Rails transaction it leaves is committed, not rolled back. Keep model calls out of transactions, or roll back in an `ensure`.
- The Python process uses about 250 MB of memory.

## Requirements

- Ruby 3.2 or later
- macOS or Linux, on arm64 or x86_64

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md).

## License

MIT
