# Changelog

## Unreleased

The first release. These change the approved design (`dspy-rb-design-v4.1.md`), each on the owner's
ruling or for the reason given.

- **uv is no longer a prerequisite** (the owner): `setup` fetches the pinned uv 0.9.5 when none on the PATH will do,
  checking it against a SHA-256 the gem pins for each machine, never one fetched from the same release.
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
  `python/tests/support/parity/` and `spec/support/parity/`.
- **Directories by concern** (the owner): `execution/`, `runtime/` and `setup/` on the Ruby side, `wire/` and
  `server/` on the Python side. The Python channel sits in `wire/`, since it carries the wire's lines and nothing else.
- **Where tests live** (the owner): each folder holds specs, helpers or data, never two; in `spec/` and `python/tests/`
  alike, helpers are in `support/` and data in `fixtures/`. A spec sits at its subject's path, one subject a file, and
  the gem's whole-package checks are in `spec/gem/`, specs that follow several parts at once in `spec/integration/`.
  Each helper has one job, kept once: what both comparisons share is in `spec/support/comparison/`, the stand-in hosts
  in `spec/support/hosts/`. Data both sides read is in `spec/fixtures/`, the saved request bodies in
  `spec/fixtures/golden/`. DSPy's notice is `LICENSE-DSPy`, once, at the root.
- **dry-rb throughout** (the owner): dry-initializer for every object with dependencies, its state declared as
  defaults and never set in a hand-written `initialize` (the `DSPyRb/HandWrittenInitialize` cop), and `Dry::Struct`
  for values. The runtime is split by concern: `Runtime::Registry` (this process's one Python, the fork hook
  and exit), `Runtime::Startup` (spawn or attach, greet, check), `Runtime::Python` (a running one) and
  `Runtime::Child` (the spawned OS process).
- **Keys never print** (the owner): `DSPyRb.config.env` holds its variables in a value that prints their names only,
  and every wire struct, `DSPyRb::LM`'s description among them, hides key-like values when inspected.
- **ruff's COM812 stays on.** Without it the formatter joins a long call's arguments onto one line.
- **`DSPyRb::LM.new(model, **options)` became `DSPyRb::LM[model, **options]`** (the owner). An LM is a program, as
  `Predict` is (the owner, for the direct calls slice, in place of Phase A's `Generation` module in the struct, since a
  struct does no I/O): an object over the `Wire::LM` or `Wire::HostLM` Python builds it from, its `description`, the
  one thing `new` takes. The description is a strict `Dry::Struct`, so an unknown or missing key raises and nothing is
  dropped. `[]` and `host` are its builders, so no `new` is overridden, and `api_key:` is refused in the one type that
  holds its options, whose constraint carries the refusal into `wire.json` for Python's reader. `config.lm` and
  `DSPyRb.context(lm:)` take only an `LM`, told by its class, so a look-alike with a `description` is refused as it is
  given (the slice 6 review's S1). An `LM` equals only itself, as DSPy's own `dspy.LM` does, which defines no
  equality; its description compares by value (nit 8).
- **A bad argument is a `DSPyRb::Error` naming where it was given** (the owner, on the slice 5 review's nit 5): every
  public constructor, builder, factory, copy, setting and context takes its arguments through `Wire::Departure.taken`,
  which names the call and where a value departs from its type, never the value (`DSPyRb::Evaluate takes no
  num_thread`, `DSPyRb::Predict cannot take instructions as given`, `DSPyRb.config.threads cannot take the value
  given`); an error a type raises itself, saying why, stands. A struct's own `new` is dry-struct's, so the specs check
  a value's strictness with `valid?`. Ruby's own `ArgumentError` for a misspelled keyword stays, and a message names a
  value's class with its article (`Error.class_of`: `an Integer`, `a Hash`, and `nil`, `true` and `false` by name), in
  Python's messages too.
- **No refused value reaches what an error prints** (the restyle review's B1 and S1): the library's error, which quotes
  the value, is never kept as the cause, since Ruby and error trackers print an error's causes, so `config.env = ENV`
  shows no variable. The gem raises nothing but a `DSPyRb::Error` of its own: the signature and tool declarations,
  `Evaluate#call`, a Module's copies and a Module or Tool with no `forward` or `call` name their place
  (`TriageTicket.input takes no field named from, a Python keyword`), and `new` of `Evaluate`, `ReAct` and
  `PythonRandom` refuses as their builders do, `ReAct.new` without `tools:` too. A string form's refusals name the
  builder given it (`DSPyRb::Predict takes no second field named a`), and a signature or tool class of no name is
  named plainly (`an unnamed signature's input`), never as its class prints. A name is quoted only when it has a
  name's form (a field declared twice, a Python keyword), since any other may be a value given by mistake. A tool's
  default or a Hub dataset's argument that JSON cannot carry names its call too (round 2's nit 1:
  `LookUp.arg's default is a Time, which JSON cannot carry`), as an LM's options do (the slice 6 review's nit 3:
  `DSPyRb::LM#call's stop is a Time, which JSON cannot carry`). An `LM` or `Metric` subclass of no name is named
  plainly (nit 7: `an unnamed LM.new`), and its advice names its own builders (round 2's nit 4: `make one with its
  [model] or its .host(name)`). A key that is no name has no path to name it by, so `Departure.taken` refuses
  it by its class first (nit 9: `Dataset.colors takes a name as a String or a Symbol, not an Integer`), and a list of
  names keeps an item that is none for the wire to refuse at its place, never sending its `to_s`.
- **`Predict.new(signature, **options)` became `Predict[signature, instructions: ...]`**, and the same for
  `ChainOfThought` (the owner). dry-initializer ignores an undeclared option, so `instruction: "x"` for
  `instructions:` was dropped without a word; the builder's Ruby keywords raise for it instead. Each is an object over
  the `Wire::Predictor` Python builds it from, the one thing `new` takes, and its call goes to `Execution::Step`.

### Phase A: callbacks over the channel

These change the approved Phase A design (`dspy-rb-phase-a-design-v1.1.md`), each for the reason given.

- **Python writes an alive line while anything of Ruby's is open in it, and one liveness window replaces 2.4's
  per-request windows** (the owner, on the slice 6 review's S2). Every `ALIVE_INTERVAL` (1 s) while a request is open,
  or a model call of one runs after its reply, `server/pulse.py` writes `{"kind":"alive"}` from a daemon thread the
  server starts with its first line and stops at the end of input, in attach mode too, and writes nothing while idle.
  Any line from Python restarts the window of every open request, 30 s (`Channel::WINDOW`, thirty intervals, so a
  stall of the GIL or a slow write is not taken for a frozen Python), so the gem waits as long as DSPy does, a
  provider's `Retry-After` included, and loses only a frozen or lost Python. A Ruby callback no longer suspends the
  window, since Python's lines go on while it waits. Hello keeps its own 120 s, admission a fixed hour
  (`Traffic::ADMISSION`), and a host's permit wait its `NoPermit`. The cost, accepted: a request stuck for good in a
  live Python is no longer cut, as plain DSPy cuts none. `Deadline`, the welcome's `defaults` and its host's
  `deadline` went with the arithmetic, so Ruby reads no LM's `timeout` or retries and an odd one (`timeout: -100`)
  reaches DSPy, which refuses it (the review's S3 and nit 5). `PROTOCOL` is 3.
- **A masked write is bounded by a stall** (the owner, on the core review's R1, which found a masked write blocked for
  good on a Python that stopped reading). A line is always written whole, as M1 has it: a Timeout or Thread#kill that
  lands mid-line takes effect once the line is whole, and only a request's wait for another thread's line can be
  interrupted; a cancel is written whole, however many interrupts follow the first. A write that makes no progress for
  30 s (`Writer::STALL`) loses the channel, in attach mode too: Python's reader drains the pipe while it lives, so only
  a stuck Python is lost. The bound is fixed and short, since it is how long a Timeout or Thread#kill waits on a stuck
  Python.
- **`RubyFailure`'s `from` is `of`:** `from` is a Python keyword, which no generated field may be.
- **A describe carries no `within`:** Python answers a describe as it reads it, on no waiting thread, so only the
  requests that take a pool thread name the callback they are made within.
- **Names without pairs or shadows:** `Wire::Types::JsonValue` beside `Values`; the callbacks' messages in
  `wire/in_flight.rb`, beside `runtime/channel/callback.rb`; the channel's ends `replies` and `requests` beside its
  `writer`; Python's exception for a stopped chain is `Halted`, in `server/traffic.py`, beside the `Cancelled` reply.
- **The channel has a module directory, `runtime/channel/`** (the owner), split as the design planned before the
  class-length limit forced it, and one step further: `Channel::Exchange` (the design's `Flight`: one request and every
  line Python writes for it), `Channel::Traffic` (the open exchanges, Python's pool slots, the first loss),
  `Channel::Writer` (lines whole, or the channel lost), `Listener` and `Callback`. Python's side names
  them `Exchange` and `Traffic` too, and its `Callbacks` is `Ruby`, beside no singular and plural pair.
- **`runtime/` never names `execution/`** (the layering rule): a request carries a report proc and a serving proc the
  execution context makes, in place of the design's captured context on the exchange.
- **What a request spent is one value, `DSPyRb::Spend`** (the owner), on predictions and errors alike, and a line that
  breaks the wire reads as a `Values::Fault` value, raised to the waiting caller as `DSPyRb::Malformed`.
- **Every error raised for a request is a `DSPyRb::RequestError`**, carrying what the request spent, as far as Ruby
  knows, and its id (the review's S6 and nit 7): `Malformed` and `Unavailable` too, with the calls that arrived before
  the line broke or the channel was lost, and a program adds them to its spend. The id is the error's, not the
  `Spend`'s. A reply of a kind not asked for is `Malformed`, and a nested request's stop kept from a callback is raised
  as a `Stopped` with its own request's spend.
- **The listener reads Python's lines, not `Wire`** (the owner): the JSON, the kind, the shape, and the `Values::Fault`
  a broken line reads as. `wire/` keeps its definitions, `KINDS`, `write` and where data departs from a shape, and
  names nothing above it; a spec checks the layers by the constants each file reads. The shared files (`errors.rb`,
  `secrets.rb`, `version.rb`) name no layer either: a reply becomes its error in `Channel::Exchange#error`.
- **A line Python would write that breaks the wire is a value, `Mismatch`, as on Ruby's side** (the owner): the
  checker returns it, and `lines.line` gives the line or it. The recorder counts such a call unrecorded, and a reply
  fails its own request, its error named `Mismatch`. `MismatchError` is raised only by `line_or_raise`, for a line made
  of values already read or checked, where a break is a fault in the gem.
- **`DSPyRb::Example` is a value in `values/`, beside the wire's own `Wire::Example`** (the owner): the design made
  it one wire struct, but the wire names nothing above it, and DSPy's readers (`[]`, `to_h`) would replace the ones
  dry-struct writes a message with. Both hold `record` and `input_keys`; `Example#wire` and `Example.of` cross between
  them. Input keys are Symbols in Ruby and names on the wire.
- **Python's value rules are in `server/conversion.py`, not `server/values.py`** (the owner), beside the existing
  `values.py` of Python's own values.
- **Nested model calls and counts are added up the chain of exchanges as each nested request replies** (S8), built
  in the Evaluate slice: a request's spend lists its own calls, then those of each request made within its callbacks,
  and sums their `unrecorded` and `running`. A nested request that replies after its parent counts in its own spend
  alone, since the parent's reply froze its spend; its calls still reach the callback's listeners.
- **Evaluate's options cross as two wire structs, one for each of DSPy's signatures** (the owner), in place of the
  design's one `options: Values`: `Wire::EvaluateOptions` for `Evaluate.__init__` (`evaluate.py:71-85`) and
  `Wire::EvaluateOverrides` for its call (`:117-128`). Each is strict, so a misspelled key raises where DSPy would drop
  it, and a spec checks both against `inspect.signature`. Python passes the first to `dspy.Evaluate(...)` and the
  second to its call, so DSPy merges them itself. A path in either is named in full (`Wire::Types::Path`), since
  Python's working folder may not be Ruby's.
- **`EvaluationResult#spend`**, the owner's one `Spend` value, in place of the design's `calls`, `unrecorded` and
  `running` on the result. A row's prediction carries no spend of its own; the result's holds every call.
- **The metric's stand-in takes `(example, prediction)`**, since Evaluate passes no trace (`evaluate.py:175`); the trace
  comes with Phase B's optimizers.
- **An object's metric is named by its class's last name** (`Judges::Halving` shows as `Halving`), as Python's
  `__class__.__name__` carries no module; a Module's stand-in class takes its name the same way. A metric left out is
  refused in Ruby, where DSPy would fail every row.
- **An evaluate's `component`** names the predictor it scores, as the program holding it names it, and its spend joins
  that program's, as a predictor call's does. A kept LM's history keeps an evaluate's workers' worth of calls (its
  call's `num_threads`, else its own, else DSPy's) when they outnumber the server's threads.
- **`shapes.py` writes a union too long for a line on a line of its own in parentheses, else one member a line**, as
  ruff format does.
- **The attach-mode slot is taken as each call's frame opens, and the request checked again once it is taken** (the
  owner, enforcing decision 3: no model call or callback once a request has answered or been cancelled). Only S7's
  mechanism changes: a call that waited for a slot while its request was cancelled is refused, unsent, before any
  host hook runs. A slot is never given back while its call may still run (Phase A: certain call ends).
- **A slot's wait is bounded by the host's deadline** (the owner, on the slice 4 review's S1). A call that finds no
  slot free within it fails unsent, so no model call, drain or exit waits for good: a `DSPyError` whose message starts
  `NoPermit:`. The host's alive lines keep Ruby's window open while a call waits for its slot and then runs, so its
  reply arrives and the host stays attached (the slice 5 review's S1).
- **`DSPyRb.config.logging`** (the owner): DSPy's own switch (`dspy.disable_logging()`, `utils/logging_utils.py:40`)
  as one setting, on by default as in DSPy. A spawned Python applies it as it starts, from `--logging` or
  `--no-logging`; an attached host's logging stays the host's. The specs turn it off, and the one spec about a logged
  line turns it on and reads stderr.
- **A built-in metric's options are typed keys of `Wire::Metric`** (`frac`, `threshold`, `decompositional`), in place
  of the design's `options: Values`, by the owner's rule that options crossing the wire are a struct mirroring DSPy's
  own. Each factory takes only its metric's options, as Ruby keywords, and a spec checks them against DSPy's
  signatures; Python passes them whole, for DSPy to check.
- **The evaluate parity cases** follow 5.3 with these changes. The threads case is made with 8 workers and called
  with 4, since 8 is DSPy's default and dropping it would change nothing; its metric's peak of calls in flight shows
  the workers DSPy ran, and its saved file the metric's name, so both controls fail for their own reason. Evaluate
  over ReAct came with the tools slice. The harness compares an evaluate's calls sorted, takes the warnings a case
  expects (a raising metric's), and leaves the calls of a metric's judges, which each case names, out of its
  instruction check.
- **`lm` is optional on `evaluate` and `measure`** (the owner, on the slice 3 review's S2): Ruby refuses "no LM" only
  for a Ruby predictor's own call, and Python sets no LM when a request names none. An evaluate or a metric with none
  runs as DSPy runs it: on a host, on the host's configured LM (the slice 4 review's S2); in a spawned Python, DSPy's
  metrics that call no model and a Ruby Module score, and a predictor's rows each fail.
- **A ReAct's tools are called back by `Execution::Toolbox`** (`execution/toolbox.rb`), a file design 4 lists no
  place for, which also takes over filling defaults from `tool.rb`: it finds the tool DSPy names, the last of a name
  winning as in DSPy's table, and fills its declared defaults, in the execution layer beside `Evaluation`, which calls
  a ReAct's tools back for an evaluate too. `Tool` keeps what it declares.
- **A tool's `description` and `defaults` are its class's**, as all it declares is: a tool's own options
  (dry-initializer) may take any name, and `args` and `text`, which read DSPy's view back, are an instance's.
  `Tool#text` reads `ToolDescribed`'s `text`, DSPy's `str(tool)`, so the wire carries nothing Ruby does not read.
- **The stand-in's text and annotations are plain attributes, and its names its code's**; only `__signature__`, which
  a function does not declare, is set with `setattr`. `build.predictor` takes the server's `Ruby`, for a ReAct's tools.
- **A tool's stand-in is bound by Python as a function written in its arguments' order** (the owner, on the slice 4
  review's nit 1), in place of the design's keyword-only signature over `**args`. Its code is `_Answers.standin`'s,
  given the tool's arguments as its locals, positional until a required one follows a default and keyword-only from
  there, as Python takes them, and bound to its answers. So a required argument the model leaves out fails with
  Python's own `TypeError`, in DSPy's frame, as a hand-written tool's does. Each default in its code marks an argument
  left out, so only those DSPy gave cross and Ruby still fills its declared defaults, which `__signature__` shows DSPy.
- **A tool's stand-in survives DSPy's deep copy** (the slice 5 review's nit 2): a copy shares its thread-local answers,
  as `copy` shares a function, so `Module.deepcopy`, which GEPA makes of each candidate
  (`teleprompt/gepa/gepa_utils.py:209`), copies a ReAct over one whole and warns of nothing.
- **A callback's `DSPyRb::Prediction` crosses as its outputs, whatever returns it** (nit 2): one rule, in
  `Execution::Context.serving`, so a tool's reaches DSPy as its own `Prediction`, as a metric's and a program's do. As
  in Python, a ReAct's History holding one then dumps its messages as text, with Pydantic's warning on stderr
  (`adapters/types/history.py:79-87`); since the checks print no warning, no parity case covers it.
- **A field or a tool's argument named as a Python keyword is refused as it is declared** (nit 3), since no
  hand-written Python signature or function takes one; a soft keyword (`match`, `type`) is a name. A spec checks the
  list against the environment's `keyword.kwlist`.
- **A tool's `call` that takes an argument by its place is refused** (nit 4), since DSPy gives none so, and a ReAct
  holds a frozen copy of its tools, as Python holds those it was described with.
- **A key one predictor kind takes is refused on any other** (nit 7): Python's builder refuses a ReAct's `tools`,
  `max_iters` and `task`, and a ChainOfThought's `reasoning`, on another kind, which DSPy would build without them.
- **The tools parity cases' five tools differ from P-T1's** in shape, not in kind: `book_room`'s eight arguments are
  split between it and `search_docs`, and `k`, `x` and `y` are `limit`, `first` and `second`, since the specs keep
  RuboCop's limits on a method's parameters and their names. Every kind of argument P-T1 had is still among them.
- **A raising tool's parity case compares its traceback by its frames' functions and its last line**: bodies and
  outcomes are compared with each frame's path, line and source left out, and a body's length counted again, since a
  path is the machine's. The golden file holds no path.
- **The stand-in provider's tool calls have ids of their rule's place and their own** (`call_1_0`), so both runs of a
  case send the same ids back, in every shape but Gemini's: a `functionCall` carries none, so lm15 numbers them
  (`tool_call_1`) and LiteLLM gives each a random one, and a Gemini case through LiteLLM could not match byte for
  byte. No Gemini case exists.
- **Known difference: a nested predictor's DSPy error let through a tool.** A tool that lets the error of a predictor
  it called pass is re-raised in Python as that very exception, which keeps the frames it first gathered, so the
  traceback DSPy shows the model differs from hand-written DSPy's from its fifth frame on. No parity case covers it.

### Phase A: datasets

These change the datasets slice of the Phase A design (2.10, 3 and 4), each for the reason given.

- **A load names its source as one of three typed shapes**, in place of the design's `loader`, `arguments` and
  `options: Values`, by the owner's rule that options crossing the wire mirror DSPy's own signature:
  `Wire::DSPyDataset` (DSPy's four datasets, by name, with every option their classes and DSPy's `Dataset` take, as
  `Wire::Metric` holds every metric's), `Wire::HubDataset` (`from_huggingface`, load_dataset's own open arguments and
  options as values) and `Wire::DataFile`. A spec checks each against DSPy's signatures; a key one dataset does not take
  is DSPy's to refuse. `DSPyDataset`, not `Dataset`, so `Dataset` means the loaded value alone.
- **A permute names its `draw`, not its `method`**, which would hide `Object#method`, with typed keys (`seed`, `k`,
  `train_size`, `test_size`, `random_state`) in place of `options: Values`. A seed gives `random.Random(seed)`'s order;
  none, DSPy's DataLoader's on Python's global random, the gem's draws on it one at a time, under one lock. A key the
  draw does not take is refused. Ruby's `sample` takes its `count` by its place, as DSPy's `n` and Python's `k`, named
  for what it holds, since no Ruby caller names it.
- **A seeded split is DSPy's own though other threads draw from the global random** (the slice 5 review's nit 1), as
  LiteLLM's retry backoff does (`litellm/utils.py:8611`): while DSPy's `train_test_split(random_state:)` runs, its
  thread's `random.seed` and `random.shuffle` (`datasets/dataloader.py:161-165`) go to a copy of the global random,
  every other thread's to the global one, and the global random is then left where DSPy's own calls leave it. So while
  a seeded split runs, an identity check on `random.seed` or `random.shuffle` sees the dispatch, in a host's process
  too (the owner).
- **`DSPyRb::Dataset` is a module of DSPy's loaders, as `DataLoader` is, and `DSPyRb::Metric` an object over the
  `Wire::Metric` Python builds it from**, its `description`, as `LM` is (the owner: a class is either a value, a struct
  doing no I/O, or an object, never both). A load gives a `Values::Dataset`, since structs live in `values/` and
  `wire/` alone, and a spec fails when a struct has a method written beyond them. `Metric`'s builders are its own and
  `new` takes only its description; it equals only itself, as DSPy's metrics do. `Evaluate` tells one by its exact
  class and hands `execution/` the description, so a Ruby metric wrapping one, which a delegator's `description`
  answers for, is still called back as Ruby's (the slice 6 review's B1), and so is a subclass, whose own `call` is
  then the one that scores (round 2's nit 1; refusing subclasses would refuse one that only adds a method).
  `Execution::Rows`, the rows DSPy loads and the orders it gives, asks for loads and permutes, for `Dataset`,
  `DataLoader` and `PythonRandom`. Split names are Symbols, as Ruby's names are elsewhere (`split[:train]`).
- **An evaluate's results cross as `Wire::Result`**, after DSPy's own `EvaluationResult.results`, in `Evaluated`'s
  `results`, as `EvaluationResult#results` holds them: the design's `Row` would pair with `Execution::Rows`.
- **A loader Hugging Face's `datasets` serves, and `Metric.math_metric`, are refused without the data group**, naming
  `dspy-rb setup --with data`, where DSPy would raise `ModuleNotFoundError` or advise `pip install`. Colors needs no
  group.
- **`Metric.math_metric` is the method of a MATH never loaded**, as a Python user takes `dataset.metric`: it reads
  nothing of its dataset (`datasets/math.py:27-33`), and DSPy names its column `metric`.
- **`setup` syncs with `--no-default-groups`**, in place of `--no-dev`: the checks' environment holds every group
  (`default-groups`), and `setup` adds only the group it is asked for (`--with data`). Without the group no git runs:
  checked with a `git` on the PATH that logs and fails. `bundle exec rake setup` builds the specs' environment with
  it.
- **`setup` compiles the environment as it installs it** (`--compile-bytecode`), and `rake python` the checks' own
  first: `math_equivalence` holds an invalid escape, which Python warns of the first time it compiles the file.
- **A Hub dataset's local folder is named in full** when it exists from Ruby's working folder, as a file loader's path
  is, since Python's may differ.
- **A bad argument to a data call is a `DSPyRb::Error` naming the call** (the slice 5 review's nits 4 and 5), as every
  call's is. A key a source takes not, `name` among them, reads `Dataset.colors takes no train_sise`, and a value of a
  type it takes not names where it departs (`DataLoader.from_json cannot take input_keys[1] as given`).
  `PythonRandom`'s seed and a sample's count are Integers, a split's sizes numbers and its `random_state` an Integer. A
  count the rows cannot give, a negative one too, is Python's own `ValueError`, so the wire's `k` is any Integer.
- **A loaded column a reader of `Example` would hide names `fields:`** to leave it out (nit 6), since a loader's rows
  cannot be renamed; the design refuses such a column (section 11, S1).
- **The load size, measured** (design 2.10, critique consider 15), by the slice 5 review: a 200,000-row, 53 MB CSV
  loads in 9.4 s through one `loaded` line, the Ruby process at 503 MB resident, and 16 loads at once take 0.2 s.
  HotPotQA unsized, about 23,000 small rows, is well inside that.
- **The data parity cases' controls are a Python reference with another seed, and one taking other fields**, since a
  control changes the Python side alone; Ruby's own shuffle, the design's control, is a planted mistake instead.
- **The specs keep Hugging Face's datasets offline, to a cache of the run's own** (`HF_HOME`, `HF_HUB_OFFLINE`), and
  the datasets of DSPy's that download stand in, in Python's tests, as small made-up rows in each dataset's shape;
  `rake conformance:fetch` is slice 7's. DSPy's disk cache, which each `import dspy` opens, is in a folder of the run's
  own too (`DSPY_CACHEDIR`), in the specs, the Python tests and `rake python`'s stubtest, so neither suite writes to
  the home folder (the slice 5 review's nit 10).
- **`shapes.py` writes a `Literal` too long for its line one value a line**, as ruff format does.

### Phase A: the first conformance cases

These change the approved Phase A design's conformance suite (5.4, 5.5, decision 5, and the change after approval of
2026-11-27), each for the reason given.

- **The 39 first cases run in the default `rake`, offline** (`spec/conformance/`): each docs example's own code, from
  `spec/fixtures/conformance/docs/3.5.0.json`, run by `python/tests/support/conformance/reference.py`, beside
  its page's Ruby translation, on the stand-in provider's OpenAI Responses shape under the docs' `openai/gpt-4o-mini`.
  Every request is compared whole, path, headers and body, in the order made, as the design has it; only a case marked
  `concurrent`, whose calls run at once on threads and so arrive in any order (`cheatsheet#9` and `tutorials/rag#14`,
  each an evaluate), has its compared sorted (the slice 7 review's S4). Every outcome is compared as JSON, and the
  bodies of the 6 cases that call a model and read no fetched data against golden files
  (`spec/fixtures/golden/conformance/`), in the same order, which `rake parity:golden` rewrites with parity's. The RAG
  cases' bodies hold their dataset's text, whose source states no licence, so they keep none.
- **One translation for each page, a plain class with one method for each docs block**: `block12` for `#12` and
  `doc3` for a docstring's `#doc3`, since RuboCop's `Naming/VariableNumber` refuses the design's `block_12`. A case
  runs its chain in page order: its block, each it continues by the docs inventory's `continues`, and each a swap
  stands in for.
- **What a reader is shown is an outcome of its own, `shown`**: each top-level expression's value, as a notebook, a
  doctest and the interactive interpreter display it, and what each `print` is given; a translation shows them with
  `show`. Both sides give a value one JSON form (`python/tests/support/conformance/seen.py`,
  `spec/support/conformance/seen.rb`): an Example's and a Prediction's fields as ordered pairs, a tool by its name,
  description and DSPy's arguments, and a program whole, as DSPy builds it: each predictor's instructions, demos and
  fields, each field's role, type, prefix and description, and each ReAct's tools, DSPy's `submit` among them, and
  `max_iters` (the slice 7 review's S2). Only Python can describe a program so, so Ruby's side sends the reference its
  program's description, which the gem's own code builds into DSPy's objects there, read as a docs program is. Python's
  named outcomes are read from the namespace, with no `exec`'d epilogue. Both sides go through the one reader, so
  `test_seen.py` pins it on its own, a demo among what it reads, since no case's program has one (the slice 7 review's
  round 3, nit 1).
- **A block that raises shows its error's class, and the next block runs**, as a notebook shows a cell's error and a
  doctest runs its next example. `tutorials/rag#12` is broken as written in DSPy 3.5.0: `SemanticF1` gives a
  `Prediction` (`dspy/evaluate/auto_evaluation.py:62`), which its `f"{score:.2f}"` cannot format (`Prediction` has
  `__float__`, no `__format__`), a `TypeError` in Python and in Ruby alike; `rag#14`, which needs its metric, runs.
  Every case compares each block's error, whether it shows them or not (the slice 7 review's S3): its block and class,
  and its message when it came out of DSPy's code, which Ruby's side has as Python's; one the docs' own code raises is
  a language's, in that language's words. A case declares the errors its blocks raise (`raises`), which the stand-in
  run checks, so `conformance:live` knows them.
- **`Given` holds the Python a fragment leaves undefined**, beside the design's `Swap`: an import, the home page's
  message, calendar and search, the tools pages' index and search index, and `cheatsheet#9`'s devset, metric, threads
  and program, each with its reason, run before the first block; the translation gives its own. A swap's Ruby side is
  the translation's own method for the block, since Ruby code in a string would need `eval`, so `Swap` holds no
  `ruby`. The one swap opens `tutorials/rag#8`'s file where its code downloads it.
- **Every LM takes the stand-in's address, with DSPy's cache and retries off**, as the design has it (the slice 7
  review's nit 1): `reference.py` patches `dspy.LM`'s constructor, so a docs block's own LM reaches no network, and the
  harness prepends the same options to `DSPyRb::LM.[]` while it runs (`spec/support/conformance/stand_in.rb`). OpenAI's
  requests go under `/v1`, every other provider's to the address itself. A spec pins the reference's offline settings,
  LiteLLM's variables and Hugging Face's, and an LM a docs block makes on the stand-in (nit 2). The stand-in's Anthropic
  usage carries the cache counts every real reply has, without which lm15 reads the input as unknown, so its calls are
  priced as a real one's are (nit 4).
- **The docs inventory is the suite's own** (decision 5, as the owner approved it): its scripts are
  `python/tests/support/conformance/inventory/`, held to the repo's Python standards, and
  `python -m tests.support.conformance.inventory` writes `examples.json` and `docs/3.5.0.json`, in
  `spec/fixtures/conformance/`, from DSPy's checkout at the tag and the notebooks its pages link,
  both under DSPy's MIT licence. The modules are the inventory's `extract.py` (`blocks`), `api_extract.py`
  (`docstrings`), `analyze.py` (`rules` and `analysis`), `overrides.py` and `report.py`'s writer of `examples.json`
  (`records`); its report scripts, which write `inventory.md`, stay with it. On the repo's Python 3.12 they write the
  inventory's own scripts' output byte for byte. That output differs from the inventory's `examples.json`, made on
  Python 3.14, in three records: 3.14's `symtable` refuses a block's top-level `await`, which 3.12 reads, so
  `api/modules/RLM#12` continues `#10` and gains RLM's own reason, and `learn/programming/mcp#5` and `tools#6` (both
  redirected, outside the site) read their names; the repo holds 3.12's.
- **The docs JSON holds the code of every one of the site's 722 blocks** by its id, as the design has it, which the
  cases' 45 are among, unchanged.
- **DSPy's MIT notice goes with every copy of its docs code** (the slice 7 review's S6): `LICENSE-DSPy` at the root
  holds it once, the two JSON files carry it whole, and `overrides.py`, whose home-page blocks are DSPy's, and each
  translation, with the Python its cases run beside it, point to it at the top.
- **The index**, `spec/fixtures/conformance/index.yml`, lists all 633 site examples once each with a status (`case`,
  `ruby_port`, `pending` with what it waits for, `python_only` with the inventory's reasons verbatim), written by
  `rake conformance:index` from the repo's `examples.json`; a spec writes it again and compares, so a clone does too.
  A pending example the gem already runs waits for a case of its own and for what the inventory says that case needs:
  a given for each name it leaves undefined, a swap for each service, each file fetched, its Python packages, and a
  reply that settles what the stand-in cannot; one a case's chain already runs says so (the slice 7 review's nit 5).
  No site example's program holds a `dspy.Retrieve`, so none is pending on saving: the docs at the tag, the notebooks
  they link and the docstrings the API pages render hold `Retrieve(` only in `cheatsheet#5`, a bare `Retrieve` whose
  own `dump_state` works, in `learn/programming/7-assertions` (redirected) and in the cs224u notebook (community). A
  program holding one fails `dump_state` and `save`, since `Module.dump_state` passes `json_mode`
  (`dspy/primitives/base_module.py:158`) and `Retrieve.dump_state` takes none (`dspy/retrievers/retrieve.py:31`).
- **`rake conformance:fetch` downloads each case's files once** into `tmp/conformance/files/`, or
  `DSPY_RB_CONFORMANCE_DATA`, never committed: today the RAG tutorial's `ragqa_arena_tech_examples.jsonl`. A case
  whose file is missing fails, naming the task. Both sides run with `HF_HUB_OFFLINE` and `HF_DATASETS_OFFLINE`.
- **`rake conformance:live`, paid and never in the default `rake`**, runs the Ruby side of the 8 cases that call a
  model on `openai/gpt-4o-mini` (Responses), `anthropic/claude-haiku-5-5` and `gemini/gemini-3.1-flash-lite`, and the
  smoke: one question on each of the four request shapes under each adapter, 12 calls. It checks completion and
  parsing, never a score (the slice 7 review's S5): a case fails at an error of the gem's, DSPy's among them; at any
  other but those its case declares, which DSPy's docs code raises on the stand-in too (today `tutorials/rag#12`'s
  `TypeError`, in `rag#12` and `rag#14`); at a declared one that never comes; and at an evaluate any of whose rows
  failed or did not parse, which DSPy scores as `failure_score` and goes on from. Each evaluate is cut to 5 rows, only
  while the run spends. Keys come only from the environment, and the files cases read from `conformance:fetch`: with
  one missing it refuses, `Conformance::Missing`, before anything starts, naming each, and the task prints that alone;
  any other error keeps its trace (nit 6). Its `on_call` ledger prices every call by its usage against the run's dated
  table, a call after a stop too, and stops the run by `throw`, past every rescue, once the calls that may be in
  flight, the 5 rows of an evaluate each taken to cost as much as the dearest so far, could pass the $1 cap, and at
  any call whose price is unknown (a model outside the table, no usage, or DSPy's `cost` nil), which it never counts
  as nothing. It throws only on the run's own thread: a late call a follower reports is counted, and the stop comes at
  the run's next call (nit 3). A call Python could not record never reaches `on_call`, so it is priced as nothing.
  Specs prove the stops, and run the whole run on the stand-in with made-up keys: the smoke, each case on each
  provider, the cut, a gem error, failed rows and a declared error that never comes.
- **The suite's Python writes its output to a log**: the gem's Python starts for it with its stderr in the run's
  caches, since a docs evaluate asks DSPy to draw its progress and table, which the gem sends to stderr.

### Phase A: direct LM calls

These change the direct calls slice of the Phase A design (2.13, 3 and 4), each for the reason given.

- **`DSPyRb::LM#call` is a program's call, delegated to `Execution::Step`**, in place of the design's `Generation`
  module in the LM struct (the owner: a struct does no I/O, and programs are objects). A `Generate` names no component
  and takes no adapter, which a request now takes only when its shape has it, so a context's adapter never reaches one.
- **The prompt and the options are refused in Ruby, before any Python starts**: a prompt that is no text, or no text
  in UTF-8, names the call (`DSPyRb::LM#call takes a prompt of text, not an Integer`), and the options go through the
  LM's own `Wire::LM::Options`, so `api_key:` is refused as it is for the LM.
- **A direct call's messages and settings are read from its prepared request as it is sent**, since its prompt is a
  string and DSPy builds its request after the call starts (`dspy/clients/execution.py:94-131`). A failed direct call
  is still recorded, with the messages it sent (Phase A: certain call ends). A call of several candidates records one
  assistant message for each output, where DSPy's `inspect_history` prints the first (the slice 6 review's nit 1),
  and its kept LM's history is bounded as a predictor's is.
- **`generate` is served in `server/serve.py`, beside a predictor's call**, in place of the design's
  `server/generation.py`: it is one call of DSPy's under the request's settings, and a module of its own would hold
  nothing else.
- **The outputs are frozen**, as a prediction's are, and an output DSPy gives as a dict is a Hash with String keys.
- **The direct call parity cases** follow 5.3, with a second control: two candidates with `n` dropped make one request.
- **A call carries `cost_details` beside `cost`** (the owner, after the slice 6 review), as DSPy's history entry holds
  them (`dspy/clients/execution.py:565-566`, `dspy/clients/costs.py`): reported, estimated with the price map's source,
  or unknown with DSPy's reason; absent when DSPy gives none, predictor and direct calls alike, and a parity case
  compares a predictor call's with the entry's. DSPy prices from its bundled map, which `__main__.py` keeps by
  `setdefault` (R8) since the same map tells DSPy what a model supports. An app that wants another sets DSPy's own
  variables in `config.env`, `LITELLM_LOCAL_MODEL_COST_MAP` to `"False"` and `LITELLM_MODEL_COST_MAP_URL` to its map,
  which DSPy reads once a process, keeping its bundled one when the map holds under half as many models: a spec proves
  it with a `file://` copy and a made-up model, and no network. No setting of the gem's repeats them, and the gem sums
  no cost.

### Phase A: certain call ends

These replace how the callbacks slice followed each model call (its let-go rules, the gate's permits and `Guarded`),
on the owner's approval of `dspy-rb-call-ends-design.md` with its critique's changes, M1 to M4 and S1 to S5.

- **Each model call is seen at DSPy's two seams, never through a callback** (`server/calls.py`): a frame around
  `BaseLM.__call__` and `acall` as installed, and a mark at `execution.execute` and `aexecute`, which each call's body
  imports as it runs, inside DSPy's callback layer's `try` (`clients/base_lm.py:206, 223`). The mark counts a call as
  it goes out and writes its `Call` as `execute` returns or raises, so a call a stop ends in any hook is never counted,
  and every call counted ends for certain. The let-go rules, parent call ids, `_retired`, the gate's claim and
  abandon, `Guarded`, the request's callback list and `_kept` are gone. The gem puts no callback in force: a host's
  callbacks, their list and their order are DSPy's own. The request's recorder rides in DSPy's context under a key of
  its own beside the exchange (the coordinator, departing from the critique: reached through the exchange, it would
  have `traffic.py` import the recorder, which sits above it).
- **A slot is held from before a call's first hook to after its last** (M2), and a stop in any hook gives it back:
  README.md:286's lost slot is gone. A slot in use counts the frames holding it, under one lock with the host's free
  count, and each frame's turn on it is with one call at a time. A frame's close is one holder fewer, and a slot goes
  back once no frame holds it. A call that reaches the mark with no frame of its own holds there as a frame opened
  there would.
- **Calls wait their turn** (the coordinator, on the owner's ruling that a ledger in an LM's hooks sees at most the
  host's threads' worth of calls, a nested call counting with the call it is made in): a frame's turn on its slot is
  with one call made in its hooks, for that call's whole life, or with its own send. A call made in a frame's hooks
  takes the turn while the frame is open and the turn is not lent, the check and the taking one step, so a closed frame
  lends nothing to a call its hooks left running; otherwise it waits for the turn or a free slot of the host's,
  whichever comes first, and on a free one is a frame of its own. The frame's own send waits the same way, on a free
  slot taken for that send alone. A frame gives the turn back to the frame it was made in once it has closed with
  nothing it lent its own turn to still out. So calls made at once in one hook run at once on free slots and take turns
  only on a full host, no slot has two calls out, and no call waits while a slot it could use is free. A call waits
  within the host's deadline for its frame's slot, then again for its send's turn, so at most twice the deadline in all.
  The turn covers a call's own hooks too, so on a full host the hooks of calls made at once run one after another: a fan
  of 6 on 2 slots with 0.1 s hooks takes 0.68 s, where it took 0.47 s. With a slot free nothing changes, and no design
  keeps the bound without it (review round 3, nit 1). A call made inside a send, as an engine that calls another LM,
  needs a free slot, so on a host of one slot it fails `NoPermit` after the deadline (C1). Under the coordinator's
  rulings before this one, calls made at once in one hook joined at once and went out one at a time, and a call whose
  slot was out waited only for a free one (departure (c), corrected).
- **The stop is checked before a call's slot, again once it has it, and at the mark under the reply's lock** (M3), so
  no host hook runs for a stopped request's call, and a call is counted `running` exactly when it can still go out:
  the late-stop race is gone. An async call waits for its slot without blocking its loop and off the loop's default
  executor, whose threads DSPy's own steps need (M4), on no thread at all (the coordinator, in place of a waiter
  executor, under which a wait queued for a thread missed its own slot coming back): it parks a future of its own loop,
  which each release resolves, and checks again. Only the waiter claims, on its loop, so one cancelled has taken
  nothing, and its one deadline counts from its first wait. A sync waiter sleeps on a lock of its own that each release
  lets go. Each makes that lock or future before it takes the slots' lock: the collector may close an abandoned frame
  inside a slot operation, and its release would otherwise come before the waiter sleeps, leaving it to its deadline.
- **A call's facts are read at the mark from `execute`'s `PreparedCall` and `CallResult`** (M1), the values DSPy
  writes its own history entry from, so DSPy's history is never read, and a server runs with it off. What users see
  changes in three ways (C3): `duration_ms` runs from the send to the end, so it leaves out the host's hook time and
  its guard calls; a failed direct call carries the messages it sent; and, as before, no host hook runs for a stopped
  request's call.
- **`unrecorded` counts only the gem's own faults**: a call whose facts it could not read, or which Ruby would refuse.
  One that ends after its request replied writes a `Progress` with no `call` (S1), which ends Ruby's follow of the
  call at once, as a late `Progress` Ruby cannot read does; `Progress.call` is optional on the wire. Embedder calls are
  not counted at all (C7).
- **The seams are wrapped once a process, by the first server to run, and proven by a self-test** (C2, S5): a call and
  an acall of DSPy's `DummyLM`, made through BaseLM's own seams under no callbacks, history or usage tracker, must
  each open a frame before their hooks, reach the mark between them and write one line; else the server refuses to
  start and DSPy is put back as found. A forked child's calls in a request it inherited pass through (S4): each
  recorder notes the process it was made in, so a server the child attaches records its own. A call that reaches the
  mark with no frame, as one of a class whose own `__call__` never calls BaseLM's, holds its slot there (S3), so no LM
  class is refused; one whose own `__call__` calls BaseLM's, as a metering LM's does, is framed as any other.
- **Other tools that patch DSPy, read from their source**: OpenInference's DSPy instrumentor, which LangFuse's DSPy
  tracing uses (`cookbook/integration_dspy.ipynb` in `langfuse-docs`), sets a wrapper of `LM.__call__`, `LM.acall` and
  `DummyLM`'s on each class (`_instrument`, through wrapt's `wrap_object`); MLflow's DSPy autolog adds a callback to
  DSPy's settings (`mlflow/dspy/autolog.py`). Set after the gem, a wrapper wraps the frame. Set before it, it would
  hide BaseLM's frame from its class's calls, so the gem frames it too (the coordinator, on the review's S2): a class's
  own `__call__` or `acall` that `inspect.unwrap` follows to BaseLM's, called bound as Python calls it, and put back
  as found if the self-test fails. Every call is counted, recorded and bounded by the slots either way, and a test
  runs both orders.
- **The one-hour follow stays as a backstop** (C8): a call on an event loop stopped and kept, or in a hung engine,
  never ends.

### Phase A: DSPy's test model

`DSPyRb::DummyLM` is DSPy's own `DummyLM` (`dspy/utils/dummies.py:16`), on the owner's approval of
`design-dummylm-and-examples-v3.md`, Part A. These change that design, each for the reason given.

- **A direct call carries the adapter in force** (the owner, on the slice review's B1), in place of the direct calls
  slice's "a `Generate` ... takes no adapter": DSPy's `lm(prompt)` runs under `dspy.settings.adapter`, which a
  DummyLM formats its answer with (`dspy/adapters/utils.py:24-29`). A real LM's request is the same with and without
  it, which a spec proves on the stand-in provider, and a parity case and its control prove the DummyLM's.
- **A refused answer is named by its place as every value's is** (`answers[1]'s due`, `Wire::Types.values`), where
  the design wrote `answers[1].due`.
- **The wire describes a `Hash.map` as a map** (`rakelib/wire/descriptor.rb`), so Python's view types text-keyed
  answers as `dict[str, Values]` and its reader checks each value; it described a map as plain values before. It
  also writes a union of unions as one flat union.
- **DummyLM's DSPy internals join the bump list in `server/facts.py`'s header,** the gem-wide list CONTRIBUTING's
  bump step reads, not `calls.py`'s, which lists only what its own self-test runs.
- **A callback a DummyLM's request cannot serve is refused as an LM's is** (the slice review's S1): fatal, as "takes
  no callbacks", through `Callback`'s own refusal.

### Phase B: a listener's raise stops the request

This changes Phase A's rule 2.11 (`dspy-rb-phase-a-design-v1.1.md`), on the owner's decision 1 in
`dspy-rb-phase-b-design-v1.1.md`, after its critique's M1. It ships before Phase B, and needs none of it.

- **A listener's raise ends the outermost request, wherever the call was made, and that request raises the
  listener's own error.** Phase A's rule read: "A listener that raises interrupts its caller's wait, which cancels the
  request." That cancelled only the request the raising thread waited for. For a call made within a callback (a
  Module's `forward` under an evaluate, a metric's judge, a tool's own predictor) that was the nested request, so the
  raise reached the callback as an ordinary error: DSPy scored the row or showed the model the tool's error and went
  on, and every later call was sent and billed. An evaluate of a Module sent 20 calls of 20, and a ReAct whose tool's
  predictor raised ran to `max_iters`. A listener installed inside a `forward` or a tool now stops the outermost call
  too.
- **How:** `Channel#ask` wraps the listeners of a request made within a callback. At a raise it keeps the error on the
  outermost request (`Exchange#root`, up its parents) and writes that request's cancel, the first time only, before the
  raise unwinds the Ruby code; Ruby writes its lines in order, so Python reads the cancel before the callback's answer.
  Python's cancel path, unchanged, halts every later call in the chain, a `forward` that rescues the error included,
  and the kept error outranks the `cancelled` reply. The keep and the write share one interrupt mask, as the settler's
  own cancel does, so a Timeout cannot keep the error and lose the cancel. No wire change. The error carries no spend,
  as a listener's raise on a direct request carries none.
- **A program stops too** (the owner's ruling, 2026-11-30; the design's rule speaks of requests only). Within a
  Module's call, a listener's raise is kept on its outermost program call, as a host's stop is (`Collector#hold`),
  whether it came from one of the program's requests, one of a Module it calls, or a callback of one, such as an
  evaluate's metric: the `forward`'s later requests are refused before they are sent, and that call raises the
  listener's error though `forward` rescued it. Before, each request a Module called directly made was its own
  outermost request, so a `forward` that rescued the error went on calling, and each call was billed.
- **A late call's raise loses no later call.** Once no one waits for a request, a listener's raise for its call no
  longer ends the request's follow: every later call still reaches each listener, as the README promises. Before, it
  ended the follow, so a call in flight at the raise could reach no listener. The raise still stops what runs on
  around it: a late call of a request made within a callback ends the outermost request while that runs, and one made
  in a program's `forward` stops the program while that runs. A late call of an outermost request made in no program
  stops nothing, since that request has answered or been cancelled by then.
- **A Ruby `Timeout` around one call keeps its meaning:** it is no listener's raise, so it cancels that call alone.
  One that lands while a listener runs does too in its default form, `Timeout.timeout(s)`, whose interrupt is no
  `StandardError`. One given an error class, as `Timeout.timeout(s, Timeout::Error)`, raises that class into the
  listener, where it is taken as the listener's raise.
- **The conformance ledger raises `Ledger::Over` off the run's thread**, where it counted the call and returned, so
  an evaluate of a Module ran on past its cap (20 requests under a cap of 6.5 calls' price, the run's catch giving
  `nil`). `Over` now ends the whole request. `Ledger#capped` is the one place for the stop: the reason a throw or
  `Over` carried, else the ledger's own when nothing carried it out. `Live#spending` runs through it, and a
  translation's block lets `Over` through, so it ends the live run where a block's other errors are shown and the next
  block runs. The ledger's options stay as they were.

### The docs site, and two fixes it found

- **The docs' examples run in the specs:** `bundle exec rake docs:snippets` writes each file under `docs/examples/`
  into the snippet its page imports, with its saved output, and `spec/docs/examples_spec.rb` runs each on
  `DSPyRb::DummyLM`'s scripted answers, failing when it raises, prints something else or leaves an answer unused.
- **`gem "dspy-rb"` loads the gem under `Bundler.require`,** as a Rails app's Gemfile does: `lib/dspy-rb.rb`
  requires `dspy_rb`. It is the one file left out of `Naming/FileName` (the owner).
- **A missing key's error says where the key goes:** Python's `scrub` cuts DSPy's account of a missing key before
  the key's name, so `LMNotConfiguredError` adds `(set OPENAI_API_KEY in DSPyRb.config.env)`. It names the variable
  only for `openai/`, `anthropic/` and `gemini/`, as DSPy's vendored lm15 names them
  (`dspy/_vendor/lm15/access.py:76, 132, 164, 186`), and adds nothing on a host, whose Python never reads
  `config.env`.

### The lean cleanup

- **A refusal names a class as Ruby prints it:** an anonymous subclass is `#<Class:0x...>`, not "an unnamed LM", and
  a refused `Literal` value is `values[1]`, not "its second value".
- **`DSPyRb::Permanent` is gone:** nothing read it.
- **Sign-in advice from providers survives in errors:** a message is cut only where a key may follow, so Google's
  "Your default credentials were not found. To set up Application Default Credentials, see ..." and AWS's "Unable to
  locate credentials" stay whole. Both word lists are declared once, in `Secrets`.
- **A seeded `train_test_split` no longer swaps `random.seed` and `random.shuffle` process-wide;** the lock stays.
  The race it guarded is DSPy's own, as in Python.
- **The docs inventory is gone** (its generator, `examples.json`, `index.yml`, `rake conformance:index`): no case or
  user read it. The docs JSON keeps the 45 blocks the cases run, and a bump copies them by hand.
- **Fewer, plainer tests:** 28 Python tests that a Ruby spec or a parity case already covered went, and tests lost
  their one-line docstrings, ruff's D1 off for tests. The conformance stand-in is a per-example stub, not a prepend on
  `DSPyRb::LM` for the whole suite.
- **Declared once, one job a file:** `Wire::COUNTED` is generated for Python; Python's name tables are checked against
  the wire's enums; `Settler::FOLLOW` bounds the late-call follow apart from admission; `Wire::Json` is apart from
  `Wire::Types`; the server dispatches once; comments that restated, ran long or cited a ruling went.

### Integrations: every listener takes every call

The first slice of `dspy-rb-integration-design-v1.1.md`, on the owner's approval of its decisions 1 and 2. Ruby only,
with no wire change.

- **Every listener in force takes every call, outer first, whatever another raises.** The first error raised stops
  the whole call it was made under, as "Phase B: a listener's raise stops the request" rules, and is raised once
  every listener has taken the call. Before, a listener's raise hid that call from every listener stacked inside it,
  on the caller's thread, for a request made within a callback and for a late call alike, since all three go through
  `Context.listened`. So a budget under a tracer missed a call that was sent, and billed, at each of the tracer's
  raises, and the error raised carried no spend to settle it from.
- **The stop comes at the raise, not after the other listeners.** The first error is held by its program, and kept
  on the request the outermost caller waits on, whose cancel is written, before the next listener runs. So a slow
  listener inside the raiser, such as a tracer exporting over the network, sends no call past the stop: an evaluate
  of 24 rows on 4 threads still stops at 4 requests. That request is cancelled at once whether it was made within a
  callback or by the caller itself, as an evaluate of a Predict is; `Channel` gives each call's report a block that
  does it.
- **The first error, not one wrapping them:** when two listeners raise at one call, the outer's is raised and the
  inner's dropped, so an app's `rescue` of its own error class still matches.
- **An interrupt still stops at once.** `Timeout.timeout(s)` in its default form, or a kill, is no `StandardError`,
  so no listener after it takes the call. Only a `StandardError` waits for the rest. When an outer listener raised
  first, its stop holds: the call raises the interrupt, and its program, and the request it was made within, stop
  with the listener's error.
- **Two claims of "Phase B: a listener's raise stops the request" are corrected; its rule holds.** "Every later call
  still reaches each listener" held for the later calls, but not for the raising call itself, which no listener
  inside the raiser took. "A listener's raise is kept on its outermost program call" now keeps the first error of
  the stack.
- **Ruby code DSPy calls back sees the caller's fiber storage.** A tool, a Module's `forward`, a metric, and the
  listener of a request made within one, each run with the keys of the storage of the fiber that made the request,
  as `Thread.new` would have given them. Before, each saw `nil` for every `Fiber[]` key: it ran on a thread the
  reader starts, whose fiber holds none. A late call's listener saw them already, its thread started from the
  caller's.
- **Each still runs on a plain thread of its own,** the keys set on it by `Fiber[]=` while it runs, and the thread's
  own values put back after, whatever the callback set, so even a reused thread hands no caller's values to the
  next. A new fiber would not do: its stack holds about an eighth of a thread's frames (1,354 against 10,903), so
  recursion ends early and a deep `JSON.parse` crashed Ruby 3.3 in one, and the async gem refuses to run its reactor
  in a fiber that is not blocking. `Fiber[]=` warns on no Ruby the gem supports, where `Fiber#storage=` warns on each.
  Budgets and tenants still come from closures, since a caller on a reused pool thread hands its stale storage on.

### Integrations: host mode removed

The second slice of `dspy-rb-integration-design-v1.1.md`, on the owner's approval of its decision 3. Host mode, a
Python program that runs DSPy and attaches the gem to it, served one integration, Smith's tuner and its pilot, and both
are gone. About 3,900 lines went. A gate on each model call, `before_call:`, comes next, for what a host's slots,
stops and ledgers did.

- **Attach mode is gone:** `DSPyRb.config.attach`, `DSPY_RB_ATTACH`, `Runtime::Attachment` and the welcome's host
  settings. The gem only spawns its own Python, and `Channel` and `Traffic` lose `limit=`, which a host's welcome set.
- **Python's host API is gone:** `serve()`, `Hosting`, `Channel.for_child()` and `child_args()`,
  `current_component()` and the package's exports. `python -m dspy_rb` is the one entry.
- **Host slots, frames, turns and tracer framing are gone** (`server/slots.py` and most of `server/calls.py`). Each
  model call is counted where DSPy sends it, and the self-test proves both marks as the gem installs.
- **Host stops are gone:** `DSPyRb::Stopped`, the wire's `Stop` and `Stopped`, and their branches in `Ending`,
  `Callback`, `Step` and `Collector`. An error kept on a program, a listener's raise, is raised rather than thrown:
  each later request of the program raises it before it is sent, and the outermost call raises it though `forward`
  rescued it, as "Phase B: a listener's raise stops the request" rules.
- **Host LMs are gone:** `DSPyRb::LM.host` and the wire's `HostLM` and `Host`. `PROTOCOL` stays 3: a spawned Python
  never sent or read what went.
- **A missing key's error always says where the key goes,** since no Python reads another process's environment now.
- **The tests reach their stand-ins by stubs:** the specs' played Pythons by a per-example stub of
  `Runtime::Startup.start`, and Python's tests their stand-in LMs by a stub of the server's LM builder, in place of
  attach mode and `Hosting`. The version refusals and an interrupted greeting run on spawned Pythons.
- **Kept for every user:** spend, `unrecorded` and `running`; the late-call follow and its hour; the alive line and
  its 30 s window; the fork guard; `Exchange#keep`, `Collector#hold` and `Ending`'s kept-error rule; the writer's
  stall bound; and `Traffic`'s admission.

### Integrations: keys from the app's environment

- **DSPy's Python inherits the app's environment** (the owner, 2026-11-30): a key such as `OPENAI_API_KEY` there
  reaches DSPy with nothing in `config.env`, which is for keys kept elsewhere. A spec guards it, with a control.
- **A missing key says so plainly:** the scrubbed `[model] no [cut]` reads `[model] no API key (set OPENAI_API_KEY
  in your environment or in DSPyRb.config.env)`. The scrub itself is unchanged.
