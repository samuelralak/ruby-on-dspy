# Changelog

## 0.9.0 (2026-12-09)

- **Records:** `class Contact < DSPyRb::Types::Record` with `field :name, String, desc: "Full name"` declares a pydantic model in Ruby, used as a field type: `output :clean, Contact`, also inside `List`, `Dict` and `Optional`. Results, completions, evaluate rows, metric arguments and demos hold records, so `result.clean.name` works. A loaded demo whose record class has changed its fields comes back as a Hash.
- `Contact.new` refuses unknown keys and wrong types, and makes an Integer a Float for a Float field. Records the gem gives you are frozen. Records you build, and a tool's arguments, are not.
- A field can't share a name with a method every record has, such as `hash` or `method`, or with pydantic's own names. A record can't hold itself, or an Image, Audio or File.
- `to_h` gives records as plain Hashes, as DSPy's `toDict` does. `**result` and patterns keep the records. Where a record is declared, pass `Contact.new(hash)`: a bare Hash makes DSPy warn `Type mismatch`.
- A predictor kept across a code reload, such as Rails' in development, keeps working and gives records of the reloaded class. A record you kept stays its old class, as Rails' own objects do. After you change a record's fields, such a predictor raises `DSPyRb::Error` naming the record, before any model call: build it again, as in Rails' `to_prepare`.
- `case value when DSPyRb::Types::Boolean` matches `true` and `false`.
- An evaluate of a Module that holds its predictors in an Array or Hash raises, as calling it does, instead of scoring 0.0. Hold each predictor in its own variable.

## 0.8.0 (2026-12-08)

- `inspect` shows List, Dict, Optional and Literal by their public names, such as `DSPyRb::Types::List`.
- `load_state` no longer warns about versions in a state's metadata or raises on bad metadata, as DSPy's own `load_state`. `dump_state` and `load_state` no longer need a temporary folder.
- `Predict.new`, `ChainOfThought.new` and `ReAct.new` with an `lm:` that isn't an LM raise at once, not at the call.
- A predictor description edited by hand with an invalid field name raises `Dry::Struct::Error` when built, not `DSPyRb::Refused` at the call.
- An `EvaluationResult` works as a Hash key after Marshal or YAML.

## 0.7.0 (2026-12-08)

- **Files saved with 0.6.0 may hold keys.** 0.6.0 wrote a predictor's own LM's credentials, such as `extra_headers` or `aws_secret_access_key`, into saved files. Check those files and rotate any key you find.
- `save` and `dump_state` refuse a predictor whose LM holds a credential: save `with_lm(nil)` instead. `load` refuses such a file: set that predictor's `"lm"` to `null` in it.
- BootstrapFewShot and the optimizers built on it run each predictor on the teacher's LM or the one in force, as DSPy does. With neither, BootstrapFewShot gives labeled demos alone, and raises DSPy's `No LM is loaded` once 10 runs fail: set `config.lm` or `teacher_settings: { lm: }`.
- SIMBA needs one LM object across predictors: separate LMs raise DSPy's `Multiple LMs`, even with equal settings. A shared `DummyLM` now works.
- Patterns on `spend:`, `values:`, `record:` and `input_keys:` match again.
- A `Types::Boolean` output can be named `frozen` again: read it as `result.frozen`. `Types.yes_or_no?` is removed.

## 0.6.0 (2026-12-08)

- A predictor can have its own LM and options, as in DSPy: `DSPyRb::Predict["question -> answer", lm: fast, config: { temperature: 0.2 }]`, a ChainOfThought too, and a ReAct takes `lm:` alone. Its calls go to its own LM ahead of `DSPyRb.context`'s and `config.lm`, and gates, `on_call`, `spend`, streaming, evaluates and compiles see that LM. `with_lm(lm)` gives a copy holding one (`with_lm(nil)` drops it) and `lm` reads it. A Module's `with_lm` gives a copy whose every predictor holds it, as DSPy's `set_lm` does, and its `lm` reads the one they hold, raising when they hold several.
- One call can take its own LM and options, ahead of the predictor's: `predict.call(question: "...", lm: smart, config: { temperature: 0.9 })`. `config:` refuses a key, a host and whatever `copy` refuses, such as `api_base` or `headers`: make a new `DSPyRb::LM` for those.
- `save`, `dump_state` and compiles keep a predictor's LM, never its key, and `load` reads a file holding one, such as one Python saved, where before it raised `DSPyRb::StateError`. A file holding the predictor's own LM gives it back as itself; any other loaded LM drops its host (`api_base`, `base_url`), as in DSPy, and uses its provider's key variable, not an `api_key_env`. A predictor keeps its own LM where DSPy would drop it: through a file saved with no LM, as every file saved before this release was, and through an optimizer that starts from a fresh copy, such as `LabeledFewShot`, `BootstrapFewShot` or `BootstrapFewShotWithRandomSearch`, which now tunes on each step's own LM, not the one in force. A file whose LM holds a key or `extra_headers` is refused, and a DummyLM can't be saved.
- An evaluate of a predictor whose own DummyLM gives a list of answers refuses another list in force, as a compile does, since DSPy's judges would take the predictor's answers: give one of them its answers by text.
- `prompt_cache:` turns on the provider's prompt caching, as DSPy's `CacheConfig` does: `DSPyRb::LM["anthropic/claude-haiku-5-5", prompt_cache: { mode: "auto" }]`. `copy` and a direct `call` take it too. Its keys are `CacheConfig`'s: `mode`, `prefix`, `prefix_until_index`, `retention`, `key` and `resource`. It is apart from DSPy's own response cache, and the provider may charge for cache writes. A call's `usage` counts the tokens it read from the cache (`cached_tokens`) and wrote to it (`cache_creation_tokens`).
- `dump_state` gives a Predict's or Module's state as a Hash, as DSPy's `dump_state` does, so you can keep a tuned program in a database column. `load_state(hash)` loads it, or one Python's DSPy dumped, as `load` loads a file: a Predict gives a copy, a Module loads in place. Load only state you trust, as with a file.
- A predictor asked for several answers, such as with `n: 3`, keeps them all: `result.completions` holds each as a Prediction, in DSPy's order, so `result.completions.map(&:answer)` lists them. Before, only the first was kept. A Prediction you make yourself has none, and an output can no longer be named `completions`.
- `DSPyRb.inspect_history(result)` prints the model calls behind a result, or an error's `spend`, laid out as DSPy's `inspect_history` prints them to a file; `DSPyRb.inspect_history(result, 3)` prints the last three. It prints no time, which calls don't record, shows tool calls and a list of images as `spend` records them, and hides key-like text, as a call's `inspect` does.
- A missing key now names its variable for a model written `provider:model` too, such as `TYPESAFE_API_KEY` for `DSPyRb::LM["typesafe:jev-latest"]`, and for a dated model such as `anthropic/claude-sonnet-4-5-20250929`.
- `inspect` and `pp` show a value by the name you use, such as `#<DSPyRb::Prediction ...>`, `#<DSPyRb::Noul ...>` or `#<DSPyRb::Call ...>`, not `DSPyRb::Values::...` or `DSPyRb::Wire::...`. A declared decision shows as you wrote it, such as `DSPyRb::Types::Noul[true => "Blocked", false => "Usable"]`.
- A predictor described by hand with a field or tool argument whose name or type the gem doesn't write is refused with `DSPyRb::Refused` before DSPy reads it.
- The 0.5.0 notes name a Module's predictor as `"triage"`; a predictor held inside a ChainOfThought at `@triage` is named `"triage.predict"`, as DSPy names it, so write `desk.with_fields("triage.predict" => { urgent: { threshold: 0.8 } })`. `desk.named_predictors` lists the names.

## 0.5.0 (2026-12-08)

- `DSPyRb.streamify` streams a Predict, ChainOfThought, ReAct or your own Module, as DSPy's `streamify` does: `stream = DSPyRb.streamify(predict, stream_listeners: [DSPyRb::StreamListener["answer"]])`. `stream.call(question: "...") { |value| ... }` gives the block each `DSPyRb::StreamResponse` (its `chunk`) and `DSPyRb::StatusMessage` on your thread, then returns the Prediction. One lambda streams on every call, from any thread.
- In a Module, each predictor a listener names streams. Where two give the same field, pick one with `predict:` and label its pieces with `predict_name:`, as in DSPy: `DSPyRb::StreamListener["answer", predict: program.draft, predict_name: "draft"]`.
- `break` or raise in the block to stop. The model call already running finishes, so it is billed, cached and given to `on_call`; nothing new starts.
- A cached answer streams nothing, so show the Prediction `call` returns. Streaming inside a tool or other code DSPy calls is refused.
- A call made in an `on_call` listener, or in a stream's block, no longer hangs when all `config.threads` are in use.
- `load` now reads back a saved demo's image, audio or file in any field, such as one the signature lacks (LabeledFewShot keeps whole trainset rows) or a text field. 0.4.0 refused it as holding DSPy's markers.
- A `Types::Boolean` or `Types::Literal` output can be one of DSPy's decisions. Give it settings with `with_fields`, such as `triage = triage.with_fields(urgent: { threshold: 0.8 })`, and the model answers with how likely each answer is, which DSPy decides by. Opting in changes what the model is asked, so measure the program again. DSPy marks this experimental, so it may change.
- `with_fields` gives a copy, as `with_instructions` does. Each output's settings replace its old ones, `nil` drops them, and `fields` reads them. `with_criteria(:urgent, { "true" => "...", "false" => "..." })` sets one output's criteria and keeps the rest.
- A Module takes them by predictor name, as it takes instructions: `desk.with_fields("triage" => { urgent: { threshold: 0.8 } })`.
- An output with no `desc:` needs `instructions:` in its settings, such as `category: { instructions: "Which team owns it?" }`, or the call raises `DSPyRb::DSPyError`.
- `save` writes them, and `load` reads a file holding them, where 0.4.0 raised `DSPyRb::StateError`.
- `DSPyRb::ReAnchor` is DSPy's ReAnchor: `DSPyRb::ReAnchor[metric:].compile(triage, trainset:, valset:)` fits each decision's threshold or weights to your metric, and gives a copy holding them in `fields`. It keeps a setting only when it beats the old one across your examples, so on a few examples it may change none. DSPy marks it experimental, so it may change.
- `compile` fills in the report on the optimizer, as DSPy does: after it, `optimizer.report` holds the scores before and after, and a row for each output, fitted or skipped. Before a compile it is `{}`. `log_dir:` also writes it to `report.json`.
- It tries each setting on your whole trainset, so it refuses a model whose cache is off. Pass `require_cache: false` to run it anyway, as on `DSPyRb::DummyLM`, which caches nothing.
- It opts in every `Types::Boolean` and `Types::Literal` output, so each needs a `desc:` or `instructions:`. Without one, the compile stops partway with DSPy's "Execution cancelled due to errors or interruption", and DSPy's log above it names the output.
- It fits a Module's predictors and a ChainOfThought's. A ReAct's answers come through its submit tool, not as decisions, so ReAnchor leaves it as it is, and DSPy raises for a ReAct alone.
- TypeSafe's Jev works as an ordinary LM: `DSPyRb.context(lm: DSPyRb::LM["typesafe:jev-latest"]) { triage.call(ticket: "...") }`. Set `TYPESAFE_API_KEY` in your environment or `DSPyRb.config.env`. `with_fields`, `with_criteria` and `DSPyRb::ReAnchor` work on it as on any model.
- Jev answers only decisions: every output is a `Types::Boolean`, a `Types::Literal` or a declared decision (below), each one a decision without `with_fields`, so each needs a `desc:` or `instructions:`. A text output or a ChainOfThought raises `DSPyRb::DSPyError` before anything is sent.
- DSPy sends Jev none of an LM's sampling settings, such as `temperature` or `max_tokens`, and `adaptations` doesn't list them. Leave `n:` off a Jev LM: DSPy raises `DSPyRb::DSPyError` for it, naming `temperature`, or makes one call anyway.
- A Jev call in `spend` and `on_call` now shows the instructions, inputs and demos it sent, as JSON, in its user message, where 0.4.0 showed an empty one.
- DSPy marks Jev's support experimental, as it does decisions, so it may change.
- `DSPyRb::Types::Noul`, `Score` and `Choice` declare DSPy's decision types, such as `Urgent = DSPyRb::Types::Noul[true => "Blocked", false => "Has a workaround"]`, `DSPyRb::Types::Score["Minor", "Major", "Critical"]` and `DSPyRb::Types::Choice["billing" => "Payment", "technical" => "Bug"]`, then `output :urgent, Urgent, desc: "..."`. `DSPyRb::Types::Noul` alone works too. A description is text, a Hash or an Array, as in DSPy. A Choice's values are Strings, Integers, `true`, `false` or `nil`. DSPy marks these experimental, so they may change.
- `result.urgent?` gives a Noul's answer, `true` or `false`, and `to_h` holds that answer. `result[:urgent]` is DSPy's decision, a `DSPyRb::Noul` with `value`, `probability` and `confidence`. `result.urgent` alone raises `DSPyRb::BareDecision`, since Ruby would read its "no" as yes, and in a metric it stops the evaluate or compile, where DSPy would score it 0.
- `result[:severity]` is a `DSPyRb::Score` (`value`, `to_f`, `level`, `probabilities` keyed by level) and `result[:category]` a `DSPyRb::Choice` (`value`, `probabilities` keyed by label).
- `case result in { urgent: false, category: { value: "billing" } }` matches a Prediction's outputs as `to_h` gives them: a Noul as `true` or `false`, a Score or Choice whole. An Example matches its fields, as in `example in { answer: String }`. 0.4.0 matched a Prediction's `values` and `spend` and an Example's `record` instead, so read `result.spend` rather than match it.
- A declaration matches its own results in `case ... when Urgent` and `in Urgent`. It is a value, not a class, so `is_a?(Urgent)` raises `TypeError`.
- `with_fields`, `with_criteria`, `save`, `load`, `DSPyRb::ReAnchor` and Jev work on them as on DSPy's own. A file's demos hold them as Hashes, as DSPy's loaded demos do.
- Pass `result[:urgent]` to the next predictor, and DSPy gets its own decision, of the declared type.
- A tool argument can't be a Noul, Score or Choice, which your tool would get as a plain Hash; declare a Dict.
- A `Types::Literal` value holding `->` works, where 0.4.0 raised DSPy's "Invalid signature format".
- A yes-or-no output (`Types::Boolean` or a Noul) named so that its name with `?` is Ruby's own, such as `frozen`, is refused as it is declared.
- A Prediction, Example, Spend, Image, Audio or File loaded with Marshal in another process, such as from `Rails.cache`, now finds an equal one as a Hash key or in `uniq`, where 0.4.0 missed it. Values 0.4.0 cached match too.

## 0.4.0 (2026-12-07)

- On Anthropic's API, for a model DSPy's model list says always thinks, such as Claude Opus 5.5 and Sonnet 5.5, `reasoning_effort: "none"` now shows in a call's `adaptations` as `dropped`. The request is unchanged, so these models may still think, at the provider's default.
- `config.cache` takes DSPy's own cache options, the keywords of `dspy.configure_cache`, as DSPy starts. In a long-running app, `config.cache = { memory_max_entries: 1_000 }` keeps DSPy's process the same size and the cache on. Unset, DSPy's defaults stay.
- A path given as `""`, such as `config.environment = ""`, is refused, where it named Ruby's working folder. An empty `RUBY_ON_DSPY_ENVIRONMENT` counts as unset, so the default folder is used.
- Examples and demos take images, audio and files, where 0.3.0 refused them, so every optimizer compiles on them, and `save` and `load` keep them, in a ReAct's history too.
- `load` sends the image URLs and file ids a saved file holds, as DSPy does, so load only files you trust.
- A Ruby metric's `trace` holds images, audio, files and Predictions as such, where 0.3.0 gave their fields, so `inspect` shows them short.
- Compiling a ReAct whose tool returns a `DSPyRb::Prediction` works, where 0.3.0 raised `DSPyRb::StateError`. A history's tool calls are still a Hash, so read them as before.
- `YAML.safe_load` reads back an image, audio, file or Prediction, and a History holding them, which YAML now writes as their fields.
- GEPA's `best_outputs_valset` holds each best output as a `DSPyRb::Prediction`, where 0.3.0 gave a Hash, so read its fields by name, not with `dig`. `inspect` shows its images short.

## 0.3.0 (2026-12-06)

- On Claude Opus 5.5 and Sonnet 5.5, a ReAct whose turns run out now ends at `max_iters` instead of failing, and on these and other Claude models, such as Opus 4.8, `n:` above 1 works without `temperature: 1.0`. On Fable 5.2, add it to your model list as the README shows and give ReAct's LM `thinking: { type: "adaptive" }`; for Claude on Bedrock, Vertex AI or Azure, pass `drop_params: true`.
- A call's `adaptations` list what went out other than asked: the gem's changes and DSPy's own, such as a `max_tokens` it filled in.
- The README now uses `openai/gpt-6-luna` with `reasoning_effort: "none"`, as OpenAI retires `gpt-4.1-mini`, `gpt-4.1` and `gpt-4o-mini` on January 14, 2027. At its default effort it takes no `temperature` or 1.0, as every reasoning model does, and a predictor with `n:` above 1 then needs `temperature: 1.0`. With reasoning off, it takes other temperatures too, such as 0.
- The Python process uses about 100 MB on Linux, not the 250 MB earlier notes said, and about 300 MB for a provider DSPy reaches through LiteLLM. DSPy's cache grows it a few KB with each new call; `cache: false` turns that off.
- Linux means Linux with glibc, such as Debian or Ubuntu. On Alpine and other musl Linux, DSPy can't load its compiled packages, so `ruby-on-dspy setup` refuses them.
- Claude Fable 5.2 has no price in the list DSPy ships, so its calls show `cost` nil. The README shows how to add it.
- A ReAct's history holds the images, audio and files it was given or its tools returned, as DSPy's does; `inspect` shows them short.
- A Ruby tool can return images, audio and files, alone or in arrays and hashes; the model gets them as DSPy sends them.
- A tool's `DSPyRb::Prediction` stays a `DSPyRb::Prediction` in a ReAct's history, where 0.2.0 gave a Hash of its fields, so read its fields by name, not with `dig`; its `to_h` has Symbol keys. Pass that history on and the model gets what DSPy sends, the Prediction as text. An image inside a tool's Prediction reaches the model as text too, as in DSPy, so return the image itself, or in an Array or Hash, for the model to see it.
- `DSPyRb::History[messages: [...]]` takes images, audio, files and Predictions in its messages, and an example can hold a Prediction without images, audio or files.
- An example or demo holding an image, audio or file is refused as `photo is an image, audio or file, which examples and demos don't take yet`, where 0.2.0 named the value's class.
- DSPy's metrics now take a prediction holding images, audio, files or Predictions, which 0.2.0 refused.
- As in DSPy, a list or Hash you change after giving it to a predictor reaches the trace as it ended, and so the demos, your metric and the optimizers, so a demo can show a step what was added after it answered. Give each call a copy, such as `steps.dup`, to keep each demo to what its step saw. Add with `<<` or `concat` where Python uses `append`, `extend` or `+=`, since Ruby's `+=` makes a new Array, which the trace never sees. Text edited in place inside it, such as `steps[0] << "more"`, shows only when something else in it changed too. If anything changed holds DSPy's custom-type markers or can't be sent, such as a `Time` or the list itself, it stays as DSPy last had it. Your trainset rows are never changed, though Python's would be.
- A Hash key or a name must be UTF-8 text, as a value must, so encode one that isn't to UTF-8, even plain ASCII in a binary String such as `"plain".b`, which 0.2.0 sent. A tool or `forward` that returned such a key left its call waiting forever.
- A value more than 90 lists or Hashes deep is refused, naming where, since JSON can't carry it. A tool or `forward` that returned one left its call waiting forever.
- When the Python process ends before it is ready, such as when it can't load DSPy, the first call raises `DSPyRb::Unavailable` at once rather than after 120 s; the Python's stderr says why.
- A Ruby error's message and the source MIPROv2 and SIMBA send hide more keys by their prefix, such as GitHub's, Slack's, Hugging Face's `hf_`, Groq's `gsk_`, xAI's `xai-` and Stripe's restricted keys, and JWTs.
- When the gem's `python/uv.lock` or `python/pyproject.toml` changes in a `path:` checkout, run `ruby-on-dspy setup` again. Until you do, calls raise `DSPyRb::SetupError`, where 0.2.0 went on with the old packages. The old environment stays under `~/.cache/ruby-on-dspy`, as after a version bump; delete it once no app uses it.
- A Module's `load` returns the Module, where DSPy's returns `None`; the 0.1.0 notes wrongly said it does as DSPy does.

## 0.2.0 (2026-12-06)

- Not yet with media: a ReAct given an image, audio or file hands its value back in its history as text, and examples, demos, optimizers and saved programs don't take media. A later release carries media there too.
- DSPy's "Type mismatch" warning shows an image, audio or file in DSPy's own short form, and long text by its start and length, so a photo never lands whole in your logs.
- Give a predictor a conversation's earlier turns as DSPy's `dspy.History`: type an input `DSPyRb::Types::History` and pass `DSPyRb::History[messages: [...]]`, each message keyed by the signature's field names. A key that names no field is refused before anything is sent when you call a predictor; inside a Module under `Evaluate` or a compile, it fails that call. A message holding a model's tool calls and their results is taken under any key, as DSPy takes it. `history.messages` reads the messages, a ReAct's returned history's too. They're frozen, so build the next turn as `DSPyRb::History[messages: [*history.messages, turn]]`.
- Give a predictor images, audio and files as inputs, as DSPy's `dspy.Image`, `dspy.Audio` and `dspy.File`: type an input `DSPyRb::Types::Image`, `DSPyRb::Types::Audio` or `DSPyRb::Types::File`, and make the value with DSPy's own constructors, such as `DSPyRb::Image.from_path("photo.png")`, `DSPyRb::Audio[File.binread("clip.wav"), audio_format: "wav"]` or `DSPyRb::Types::File.from_path("paper.pdf")`. Each runs in DSPy as you call it, starting Python if it isn't running, so make values where you make the call, not as your app loads. Each value is of its type, so `image.is_a?(DSPyRb::Image)` is true.
- `DSPyRb::Audio.from_array` takes samples as an Array, as frames for more than one channel, or packed in a binary String with its `dtype:` and `channels:`, in your machine's byte order as `pack` and Numo's `to_binary` give them, and DSPy encodes them. An integer `dtype:` takes whole numbers, `1.0` too, and refuses one it can't hold.
- `DSPyRb::Audio[...]` takes an Array of samples too, and refuses `sampling_rate:` and `dtype:` with anything else.
- `image.to_blob` and `image.media_type` give an embedded image's bytes and media type, for an image library to open. Bytes given to `DSPyRb::Image[...]` are encoded again by Pillow, as in DSPy; `from_path` sends the file as it is.
- `from_url` downloads as DSPy's does, following redirects to any host, so check a URL a user gave you before passing it.
- `inspect` shows each value as DSPy does, its base64 by length alone, and error messages show any long run of base64 the same way. A call's recorded messages show each part as DSPy's display does. An output or a tool argument of these types is refused, since DSPy would read it from the model's text; examples, demos, tool results and saved programs don't take them yet.
- Every method that takes a file or folder path takes a `Pathname` too, such as `Rails.root.join("tickets.csv")`.
- A ReAct whose tool returns a `DSPyRb::Prediction` gives its history's messages as a list, as DSPy does, where they came as one String. The Prediction is in the tool's result as a Hash of its fields. When such a history is passed back in a `DSPyRb::History`, the model sees those fields as JSON, where DSPy shows the Prediction as text.
- When a Ruby tool raises, the model sees only the error's class and message, such as `ArgumentError: unknown ticket 42`, with no Python traceback, so no install paths. This holds when the tool's own predictor call fails too. It differs from DSPy, which shows a Python tool's traceback. The agent goes on as before.
- A key in a Ruby error's message, a tool's, a metric's or `forward`'s, shows as `[hidden]` wherever DSPy shows the message: one after a name such as `api_key=` or `Authorization: Bearer`, or one with a provider's prefix such as `sk-`.
- An error whose message is `nil`, or whose `to_s` raises, no longer hangs the call: the model sees its class name.

## 0.1.1 (2026-12-01)

- `save` and `load` take a `Pathname`, such as `Rails.root.join("answer.json")`, as well as a String.
- `save` into a folder that doesn't exist raises `DSPyRb::Error`, where 0.1.0 raised `DSPyRb::DSPyError`. Create the folder first, and rescue `DSPyRb::Error` there.

## 0.1.0 (2026-12-01)

The first release, under active development. Ruby on DSPy gives you DSPy's API in Ruby, and the real DSPy 3.5.0 runs it.

### What you can do

- Declare a task as a signature: a `DSPyRb::Signature` class with typed fields, or a string such as `"question -> answer"`.
- Ask a model with `DSPyRb::Predict`, or with `DSPyRb::ChainOfThought` to have it reason first.
- Write a program as a `DSPyRb::Module` with a `forward` method.
- Call a model directly with `DSPyRb::LM#call`, as DSPy's `lm(prompt)` does.
- Give a model your Ruby tools (`DSPyRb::Tool`) and run DSPy's agent, `DSPyRb::ReAct`.
- Score a program with `DSPyRb::Evaluate`, using your own metric or DSPy's own from `DSPyRb::Metric`.
- Load DSPy's datasets with `DSPyRb::Dataset`, and your own CSV, JSON, Parquet or Hugging Face data with `DSPyRb::DataLoader`.
- Shuffle and sample exactly as DSPy does with `DSPyRb::PythonRandom`.
- Hold rows of data as `DSPyRb::Example`, and give predictors demos.
- Read and replace each predictor's instructions and demos by name.
- Compile a program with DSPy's `DSPyRb::LabeledFewShot`, which gives each predictor demos from your trainset: `DSPyRb::LabeledFewShot[k: 4].compile(program, trainset:)`. It returns a copy and leaves your program as it was.
- Compile with DSPy's `DSPyRb::BootstrapFewShot`, which keeps as demos the runs your metric passes: `DSPyRb::BootstrapFewShot[metric: method(:exact), max_rounds: 2].compile(program, trainset:, teacher:)`. A teacher program of your own and `teacher_settings: { lm: }` work as in DSPy.
- Compile with DSPy's `DSPyRb::GEPA`, which rewrites each predictor's instructions from your metric's feedback: `DSPyRb::GEPA[metric: method(:feedback), auto: "light", reflection_lm: DSPyRb::LM["openai/gpt-5"]].compile(program, trainset:, valset:)`. A GEPA metric takes five arguments, `(example, prediction, trace, pred_name, pred_trace)`, and returns a score or `DSPyRb::Prediction[score:, feedback:]`.
- With `track_stats: true`, the copy GEPA gives has `detailed_results`: DSPy's own `to_dict()` as a frozen Hash, read with DSPy's names, as `detailed_results[:best_idx]`. Keys inside are text, so validation row 0 is `"0"`, and a best output is `[candidate, outputs]`. Copies carry it, as DSPy's do, and `save` doesn't write it, as in DSPy.
- GEPA's `log_dir` keeps its run in that folder. A later compile there scores your program on the valset again, then picks the run up where it stopped, as in DSPy. `seed: nil` gives an unseeded run.
- Compile with DSPy's `DSPyRb::MIPROv2`, which proposes instructions, then picks instructions and demos by trials your metric scores: `DSPyRb::MIPROv2[metric: method(:exact), auto: "light"].compile(program, trainset:)`. `prompt_model:` and `task_model:` take a `DSPyRb::LM`. To set the budgets yourself, give `auto: nil` and `num_candidates:`, and `num_trials:` to `compile`. `seed: nil` gives an unseeded run.
- Compile with DSPy's `DSPyRb::BootstrapFewShotWithOptuna`, which bootstraps demos, then picks among them by trials your metric scores: `DSPyRb::BootstrapFewShotWithOptuna[metric: method(:exact)].compile(program, trainset:, max_demos: 2)`.
- Compile with DSPy's `DSPyRb::BootstrapFewShotWithRandomSearch`, which bootstraps several sets of demos and keeps the one that scores best on your valset: `DSPyRb::BootstrapFewShotWithRandomSearch[metric: method(:exact), num_candidate_programs: 8].compile(program, trainset:, valset:)`.
- Compile with DSPy's `DSPyRb::SIMBA`, which compares runs whose scores differ and adds demos and rules for each predictor, the rules written by its prompt model: `DSPyRb::SIMBA[metric: method(:exact), prompt_model: DSPyRb::LM["openai/gpt-4.1"]].compile(program, trainset:)`. Your metric gets `nil` for a run that raised, as DSPy passes it `None`. `seed: nil` given to `compile` gives an unseeded run.
- A metric gets what DSPy passes it. While bootstrapping, that is a third argument, the trace, as `[name, inputs, outputs]` steps, so give your metric an optional `trace = nil`. DSPy sees your metric's own parameters, so one that takes too few fails as a Python one would; a proc takes any number.
- Save a program's instructions and demos to DSPy's own JSON file with `program.save("program.json")`, and load them back with `load`. A Module loads in place and returns itself, as in DSPy; a predictor's `load` returns a copy. Python's DSPy reads the files the gem writes, and the gem reads DSPy's.
- Change the model, adapter or listener for one block with `DSPyRb.context`.
- Read the LM in force with `DSPyRb.lm`, as DSPy's `dspy.settings.lm`: the innermost `DSPyRb.context`'s, else `config.lm`, else `nil`. In code DSPy calls back (a `forward`, a tool, a metric) with none set there, it's DSPy's own, such as a teacher's LM or a new round's copy. In a gate, it's the LM the call goes to, such as the copy SIMBA gives each trial.
- Ask for another answer with a copy of the LM in force, as DSPy's own retries do: `DSPyRb.context(lm: DSPyRb.lm.copy(rollout_id: 2, temperature: 1.0)) { ... }`. It works for a predictor, a `ReAct` and your own `Module`.
- Read an LM's default call options with `kwargs`, as DSPy's `lm.kwargs`: `DSPyRb.lm.kwargs[:rollout_id]`. It never reads the LM's key, and shows a value that looks like a key as `"[hidden]"`.
- Let each model call go, or refuse it before it's sent, with a gate: `DSPyRb.context(before_call: ->(pending) { ... })`. `DSPyRb.config.before_call` sets one for calls made where no context does.
- Run your own code around tools, metrics, a program's `forward`, gates and listeners called off your thread with `DSPyRb.context(around:)`, to carry request state such as a tenant.
- Test with `DSPyRb::DummyLM`, DSPy's own test model: scripted answers, no key, no network, no cost.

### What it promises

- Every prediction and evaluation result carries its `spend`: each model call, with its model, messages, usage, cost and duration.
- Every error from a request that made model calls carries its `spend` too, except an error your listener raised.
- A program's `spend` adds up every model call made inside it.
- `on_call` listeners see each model call as it finishes. Every listener takes every call, outermost first.
- A listener that raises stops the whole call it was made under at once, an evaluate or a compile included. The first error is raised once every listener has taken that call.
- Every model call a compile makes, its teacher's, each round's, MIPROv2's proposals and trials and SIMBA's rules included, reaches your gates and listeners.
- Each model call has an `id`, unique across processes, the same in its gate and in its listeners.
- A gate can refuse a call before it's sent, by raising any error. Nothing is sent, the whole call stops, and it raises the gate's own error. Gates are asked outermost first, and one that refuses ends the asking.
- Every call a gate saw reaches your listeners once: as the call, or with outcome `"unsent"` when it was never sent, at no cost and in no `spend`. A few cases leave a call unreported, so give each reservation an expiry longer than your slowest call:
  - DSPy's process is lost: it crashes or freezes, or shutdown passes `grace`.
  - A call couldn't be recorded or read, or still runs an hour after its request ended. It goes unreported, and so does every call of that request that never went.
  - A gate never returns.
  - A listener raises an error outside `StandardError`, or an around hook raises or skips its block around a listener called off your thread.
  - Your Ruby process ends first.
- A gate that gives no answer within 60 s has its call refused with a `DSPyRb::Error`. Its own code is never cut short.
- A gate can't make model calls, and with no gate set nothing is asked.
- Keys come from the app's environment, such as `OPENAI_API_KEY`, or from `config.env` for keys kept elsewhere, such as encrypted credentials.
- A key in the app's environment or `config.env` never travels with a call: DSPy reads it itself, which is why `api_key:` is refused. A credential you pass as an LM option, such as `aws_secret_access_key:` or an `Authorization` header, travels with the LM's settings, so keep it in the environment instead. `config.env` prints variable names only, and `inspect` and error messages hide key-like text.
- Error messages are plain. Every error the gem raises is a `DSPyRb::Error`, and a wrong argument is named, never its value: `DSPyRb::Evaluate takes no num_thread`.
- DSPy's errors keep DSPy's names, and `retryable` says whether a retry may help.
- A missing key's error says which variable to set, and where.
- Ruby code DSPy calls back (tools, metrics, gates, a program's `forward` under `Evaluate` or a compile) sees the caller's `Fiber[]` storage.

### Setup and requirements

- Ruby 3.3.1 or later, on macOS or Linux, arm64 or x86_64.
- Add `gem "ruby-on-dspy"`, then run `bundle exec ruby-on-dspy setup`. It installs Python 3.12 and DSPy 3.5.0, every package pinned, in a folder of their own. You need no Python or uv of your own.
- `bundle exec ruby-on-dspy doctor` checks the install without calling a model.
- Most dataset loaders, and `Metric.math_metric`, need `setup --with data`. Without it they raise `DSPyRb::Refused`.
- `setup` installs optuna too, which `MIPROv2` and `BootstrapFewShotWithOptuna` run their trials on.
- The install lives in `~/.cache/ruby-on-dspy`. Set `RUBY_ON_DSPY_ENVIRONMENT` to move it, both for `setup` and for your app.
- Each installed copy of the gem gets its own environment, so two apps on different commits never break each other.
- `setup` removes environments whose copy of the gem is gone, naming each and its size. If the folder that held the copy is gone too, as with a removed Ruby or a deleted app, it keeps the environment and says so; delete it yourself if that Ruby or app is gone for good.
- Configure with `DSPyRb.configure`: `lm`, `adapter`, `env`, `threads`, `grace`, `logging` and `before_call`.
- `api_key:` is refused. For a key under a variable of your own naming, pass `api_key_env:` to `DSPyRb::LM[...]` and put the variable in `config.env`. `LM#call` refuses `api_key_env:`, which DSPy would send to the provider.

### Good to know

- DSPy runs in one Python process of about 250 MB, started on the first call or by `DSPyRb.start`. Each forked worker starts its own.
- Many threads can call at once, 8 by default. Wrap thread-pool jobs in `DSPyRb.capture { ... }` to keep your settings.
- The gem never cuts a long call. Limit one with the LM's `timeout:` and `num_retries:`.
- If DSPy's process is lost or freezes, the call raises `DSPyRb::Unavailable`, and the next call starts it again.
- `cost` is DSPy's estimate in US dollars. `nil` means unknown, never free. `config.env` can point DSPy at another price list.
- A tool's call and its result show in `spend.calls[...].messages` under every adapter. Under the chat and XML adapters they show, as before, as DSPy writes them in its `tool_calls` and `tool_call_results` fields. Under the JSON adapter, which calls tools natively, they were missing; now the call shows as its name and arguments, `{"name": "lookup", "args": {"key": "Rome"}}`, and the result as its text, each on a line of its own.
- `LM#call` outputs carry no `spend`. Watch them with `on_call`, or make them inside a program.
- `setup`'s cleanup assumes one machine uses the environment folder. Shared with another machine or container, it can remove the other's environments.
- A gate should answer at once, from what your app already holds. It runs on one of DSPy's threads, so other calls wait while it does. To wait for budget, reserve it before the work, or refuse and retry from your job queue.
- A listener that counts billed calls skips those with outcome `"unsent"`.
- The same `rollout_id` again is answered from DSPy's cache, with `cache_hit` true and nothing billed, once the first call has finished and on the same machine. A new `rollout_id` is a new, billed call, even at temperature 0. Two identical calls at once are both sent and billed, so guard a double click in your app.
- A copy keeps its LM's model, host and key: `copy` refuses `model:`, `kwargs:`, `api_key_env:` and DSPy's connection settings, such as `api_base:` and `custom_llm_provider:`. For another model, host or provider, make a new `DSPyRb::LM`. A `DummyLM`'s copy goes on with its script, and a `DummyLM` never caches, so a repeated `rollout_id` takes its next answer.
- Code DSPy calls back (a `forward`, a tool, a metric) runs its calls on the LM and adapter DSPy has in force there, unless it sets its own with `DSPyRb.context`; with none in force, DSPy's own error says so.
- A compile can't tell two `DummyLM`s' lists of answers apart, a copy and its original included, so one in force beside another in `teacher_settings` is refused: use the same `DummyLM` in both, or give the other its answers by text.
- Lines DSPy prints as it runs, such as `BootstrapFewShot`'s count of the traces it kept, show on your app's stderr.
- A compile or a load whose state your program can't hold, such as a model of its own for one predictor, raises `DSPyRb::StateError`. Nothing is applied. A compile's error says what it spent.
- Saving and loading use DSPy's JSON file only, never a pickle: a path not ending in `.json`, or `save_program: true`, raises `DSPyRb::Error`.
- A Module loads in place, so a load that would change a frozen part of it raises `DSPyRb::Error` and changes nothing.
- GEPA's `instruction_proposer` and `code_proposer`, and its Weights & Biases and MLflow options, are refused.
- GEPA's `log_dir` holds a pickle GEPA reads back to resume, so give it a folder only your app writes.
- DSPy checks an optimizer's options itself, such as GEPA's need for exactly one budget and a `reflection_lm`, when you compile, not when you make the optimizer.
- MIPROv2 sends your program's Ruby source to the model that proposes instructions, as DSPy sends a Python program's: your `DSPyRb::Module` classes and the signature classes their predictors use. Some keys in it show as `[hidden]`: a string given to a name such as `api_key` or `password`, and text in a string or comment that starts like a key, such as `sk-` or `AIza`. Any other key is sent as written, so keep keys out of your source. Pass `program_aware_proposer: false` to `compile` to keep the source out. A Module whose class has no source file, such as one made with `Class.new`, is proposed for without it, as in DSPy, which prints why on your app's stderr.
- SIMBA sends your program's Ruby source to its prompt model as it writes a rule, as DSPy sends a Python program's: the same text MIPROv2 sends, with the same keys hidden. For a Module whose class has no source file, SIMBA writes no rules, as DSPy writes none for a class it can't read, and can still add demos.
- A `ChainOfThought`'s `reasoning` is a `DSPyRb::Values::Reasoning`, a String, and a `ReAct`'s `history` a `DSPyRb::Values::History`, a Hash. Each reaches DSPy as DSPy's own type when you give it to a predictor, return it in a `Prediction` or keep it in an `Example`, in a Hash or Array of yours too, and a metric's example and prediction, and `Evaluate`'s results, hold them as such. Text made from one, such as `"#{pred.reasoning}"`, is plain, as in Python. YAML writes them as plain text and a plain Hash.
- A list or Hash your `forward` gives a predictor reaches DSPy as it is at that call. DSPy keeps the object itself, so when your code changes it afterward, as DSPy's tool-use tutorial appends to its trajectory, what DSPy reads back from that call later, such as SIMBA's rule prompt, GEPA's reflection and the demos an optimizer keeps, shows it as it ended in Python, and as it was at each call in Ruby. Give each call a new list, such as `steps = [*steps, step]`, and the two match.
- Input names DSPy keeps for itself are refused before anything is sent: `config`, `demos`, `lm`, `signature` and `new_signature`, and for a ReAct also `max_iters` and `history`. They're refused in a signature, at a call, and in an example's inputs under `Evaluate` or a compile that calls a predictor, a valset's too; for a Module, that example fails at its predictor's call. Rename the input. A `Predict` can still take an input named `history`. An input named `prediction` takes text or a Hash, but not one shaped as predicted outputs (`type: "content"` with a `content` key), which DSPy would take as the call's settings.
- Text holding DSPy's custom-type markers (`<<CUSTOM-TYPE-START-IDENTIFIER>>`), which DSPy reserves for its own types, is refused with a plain error before anything is sent, as reserved input names are; a tool's result or error holding them reaches the model as that plain error. Remove the markers from the text.
- An around hook must run the block it's given exactly once; one that doesn't, or runs it again, fails that code with a `DSPyRb::Error`. A hook can't hide a gate's refusal or a listener's raise: the call is still refused or stopped, whatever the hook rescues. Around tools, metrics and `forward`, a hook is plain Ruby, so it may rescue an error and return a fallback.

### Not supported yet

- DSPy's optimizers other than `LabeledFewShot`, `BootstrapFewShot`, `GEPA`, `MIPROv2`, `BootstrapFewShotWithOptuna`, `BootstrapFewShotWithRandomSearch` and `SIMBA`. You can tune a program yourself by reading and replacing its instructions and demos.
- What MIPROv2, SIMBA and `BootstrapFewShotWithRandomSearch` attach to the program they give, such as `score`, `candidate_programs` and `trial_logs`.
- Field types other than `String`, `Integer`, `Float`, `Types::Boolean`, and lists, dicts, optionals and literals of them.
- Counting calls to an embedding model in `spend`.
