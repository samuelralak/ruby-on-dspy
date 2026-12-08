# Writing code here

The standards every change keeps to, for people and AI agents alike. `bundle exec rake` checks what a tool can check; the rest is on whoever writes the change. How to contribute (setup, checks, commits, pull requests) is in `CONTRIBUTING.md`.

## Principles

- **Ruby developers write only Ruby.** Real DSPy does the work behind the scenes; nothing in the gem asks its users to write, see or start Python.
- **DSPy's behaviour, exactly.** What reaches a model is what DSPy itself would send, proven byte for byte by the parity harness. Never re-create behaviour DSPy has removed, and never change DSPy to suit the gem.
- **Evidence before design.** Facts about DSPy, LiteLLM, uv or Ruby come from their source at the pinned version, their docs, or captured output, cited by file and line; never from memory. Anything new gets a researched design and an independent critique, and is approved before it is built.
- **The right change in the right place.** Fix a cause where it lives. No patch in a caller, no special case that dodges the design, no speculative option or branch, nothing a requirement does not need. Delete before adding.
- **Settled decisions stand.** Change an agreed design or a settled ruling only with the owner's approval; never reopen one as an option.
- **Use what exists.** Prefer an established gem or the stack's own tools (dry-rb; Faraday for HTTP) to hand-built code.
- **No leftovers.** Code from a rejected attempt is deleted, not carried into the next.
- **Nothing app-specific.** The gem knows DSPy only; a tuner's or an app's driver lives in that app.
- **Plain Ruby for integrations.** No dependency on a framework, job queue, server, tracing vendor or LLM library, and the same guarantees under every worker model.

## Architecture and organisation

- **Layers,** each depending only downward, with no cycles: the public API, in folders named for DSPy's packages (`predict/`, `teleprompt/`, `clients/`, `evaluate/`, `datasets/`, `signatures/`, `primitives/`, `adapters/`) and at the top of `lib/dspy_rb/` where a kind has one file (`source`, the command `cli`); `execution/` (a call's context, which sends its requests and runs Ruby callbacks under it, and a program's collector); `runtime/` (the Python process, with `runtime/channel/` holding its channel's parts: each request's exchange, the traffic of open exchanges, the reader and writer of its lines, Ruby callbacks, windows); `setup/` (the managed environment, uv); `values/` (the gem's data); `wire/` (the messages). Tooling (`rakelib/`, `rubocop/`) stays outside what ships.
- **Module directories by concern:** a file's path is its namespace (`runtime/channel.rb` holds `DSPyRb::Runtime::Channel`), except in the API's folders, whose constants stay flat as DSPy exports its own (`teleprompt/gepa.rb` holds `DSPyRb::GEPA`, as `dspy/teleprompt/gepa/` gives `dspy.GEPA`); field types stay under `DSPyRb::Types`, the media types among them (`DSPyRb::Types::File`), with `DSPyRb::Image` and `DSPyRb::Audio` as their short names. A directory only where it holds more than one file of one concern: no single-file directories, no deep trees, no pass-through files.
- **One concern per file, and cohesion over smallness:** a file splits only when it holds two concerns. No scattered helpers, and no one-method classes made for their own sake.
- **Structs have two homes, and only two:** `Wire` for the messages that cross the pipe (generated for Python), and `Values` (`lib/dspy_rb/values/`, one per file) for every other value, the field types' descriptors included. A value is data: immutable, its methods only derive from its own fields, no I/O; logic about a value lives in its concern. A class that does I/O or holds process state is an object (dry-initializer) in its concern, never a struct. Public values are also named at the top level (`DSPyRb::Prediction`, `DSPyRb::Example`), and the field types under `DSPyRb::Types`, unless the API that makes them holds the name: `DSPyRb::Dataset` loads a `Values::Dataset`, as `DSPyRb::LM` holds a `Wire::LM`.
- **Shared types have their own home:** `DSPyRb::Types` for the public field types, `Wire::Types` for the wire's, `Values::Types` for the values'.
- **Schemas and named types live with the data they describe,** never in a behaviour or program file: a message's or value's shape is its struct in `wire/` or `values/`, and a reusable named type is in `Wire::Types` for the wire, `Values::Types` beside the values (the Examples array that demos and a devset take), or `DSPyRb::Types` for field types; a type used once is written where it is used. A program's options that cross the wire are a wire struct mirroring DSPy's own signature for them.
- **One source of truth:** the wire is defined once, as the Ruby structs, and generated for Python (`bundle exec rake wire`). Generated files say so, a spec fails when they are stale, and another when a file the gem needs is missing from its file list.
- **Settings declared once on each side:** dry-configurable in Ruby, one typed settings dataclass in Python.
- **Names say what they hold,** with one meaning per name (`instruction` is the effective text, `given_instruction` the text given). Never name a class after a core constant it would shadow. No singular and plural pair of classes or files (`Flight` and `Flights`): a collection is named for its role (`Exchange` and `Traffic`).

## Ruby

- **Objects with dependencies** `extend Dry::Initializer`: typed `param` and `option`, private readers, and the state an instance needs from birth as a `default: proc { ... }`. Derive what can be derived with a method.

  ```ruby
  class Collector
    extend Dry::Initializer

    param :names, Wire::Types::Strict::Hash
    param :parent, Wire::Types.Instance(Collector).optional, default: proc {}, reader: :private
    option :lock, default: proc { Mutex.new }, reader: :private

    def root
      parent ? parent.root : self
    end
  end
  ```

- **Never write `initialize` or override `new`;** the `DSPyRb/HandWrittenInitialize` cop refuses `initialize` outside an exception class, which keeps it only to set its message. Construction logic beyond declared defaults means a class's responsibilities are wrong: split it. A later write to an option a caller passed carries a one-line reason; an option that is the object's own state needs none.
- **Values** are `Dry::Struct` with a strict schema, so an unknown or missing key raises, and live in `values/` or `wire/`.
- **Programs** (`Predict`, `ChainOfThought`) are objects, not structs: each holds the wire value Python builds it from, and does nothing but delegate a call to `execution/`. Their `Type[...]` builder declares each option as a Ruby keyword (`Predict[signature, instructions: ...]`), so a misspelled option raises, which dry-initializer alone would ignore (its `builders/signature.rb` ends every signature in `*, **options`). `LM` and `Metric` are too: `LM["openai/gpt-6-luna", temperature: 1.0]` and `Metric.semantic_f1` each hold their wire value, the LM's a strict struct over DSPy's open option set.
- **Errors** are `DSPyRb::Error` subclasses with plain messages assigned before raising; DSPy's own errors keep DSPy's names. The whole error tree lives in `errors.rb`. An error carries its facts as one typed value (a strict struct, such as what a failed call spent), set in the one `initialize` Ruby needs for the message: no mixins, no helpers setting instance variables.
- **An expected outcome is a value, never an exception used to carry data:** a malformed line from Python is a `Values::Fault` the reader routes to its request; only the waiting caller is raised an error.
- **Methods in long form,** never endless (`def x = ...`): `def x` / body / `end`, even for one line (`Style/EndlessMethod: disallow`).
- **One property per line** in a multi-line array, hash, argument list or parameter list.
- **No `eval` of any kind,** and nothing written to dodge a cop.

## Python

- **The same rules:** one concern per module, dataclasses for values and objects alike, full type hints. No class writes `__init__` outside an exception: state is a field with a default factory, and opening a resource is a named class method (`tests/gem/test_style.py` checks it).
- **ruff format, and ruff with every rule; mypy and pyright strict.** DSPy's missing types go in `python/typings/`, checked with stubtest.
- **ruff leaves out only what no code can satisfy,** each with its reason in `pyproject.toml`: two docstring layout rules that contradict others ruff enforces (D203, D213); for the tests and their helpers, the bare-assert check, since pytest's `assert` is how a test checks (S101), and the subprocess check, since the tests start their own children (S603); for the tests alone, the missing-docstring check, since a test is named by its name (D1); but never for the code the Ruby specs run as DSPy (the references, the stand-in provider); in `typings/`, the library's own names and the `Any` DSPy returns.
- **The trailing-comma fix runs in a step of its own** (COM812), before formatting, since `ruff format` warns while it is selected: `uv run ruff check --select COM812 --fix . && uv run ruff format .`.
- **The wire's definition is generated** from the Ruby structs: change a struct, then run `bundle exec rake wire`; never edit the generated files.

## Both sides

- **Docs:** one short line for each class and module, and in Python each public function outside the tests.
- **The README and changelog are for people:** short, plain words. The README: examples first, only what a user needs to start and avoid surprises. The changelog: what changed and what to do. No rulings, review codes, internals or rationale; designs live outside the repo.
- **Comments** only for a reason the code cannot show, a DSPy quirk with its file and line, or a safety rule: one short line each, which RuboCop and `tests/gem/test_style.py` check. No narration, no restating the code, no history, no hedging. A `dspy.Signature`'s docstring is exempt: it is the instructions DSPy sends.
- **Empty lines** around each block statement, after each group of local assignments, and between a method's logical steps (`DSPyRb/EmptyLinesBetweenSteps`; `tests/gem/test_style.py` for Python).
- **A commented statement stands apart:** among declarations or steps, one with a comment above it has an empty line above that comment, and uncommented ones stay together, as `runtime/child.rb`'s options do.
- **Zero offenses** as an editor shows them, with the cause fixed. Never disable a cop or rule or raise a Metrics limit; a `noqa` names its reason. The owner's two exceptions: `lib/ruby-on-dspy.rb`, the file named for the gem so `Bundler.require` loads it, is left out of `Naming/FileName`; and the Helpdesk app's copies in `docs/examples/helpdesk/` are left out of RuboCop, since the app lints them itself.

## The docs site

Mintlify builds the site from `docs/`, and a page changes in the same commit as the code it describes.

- **Every fact from the source:** an API fact is checked in the gem's code or specs before it is written, and DSPy's behaviour links DSPy's docs or source at the pinned tag. A page shows only what the gem has; a feature gets its page when it ships.
- **Sidebar sections, as Syntax has them,** each a title over links, all alike: Start here; each tutorial (the Helpdesk; Jev); the reference, one page for each public name, in sections by concept (Programs, Field types, Decisions, Models, Data and scoring, Optimizers, Cost and safety, Saving and errors); Production guides; Examples (DSPy's own examples in Ruby), once its first page ships; Resources. A guide links the reference rather than repeating it. A new page goes in the section of its concept, and the sidebar is checked against Syntax's after any change.
- **A guide's shape:** "After reading this guide, you will know" and three to five bullets; the concept in a few lines; the code; what happens; "Good to know"; the next page. A Helpdesk chapter follows Rails' "Getting Started" instead: numbered steps, what to do if something goes wrong, and the tag to compare with.
- **The voice:** short and plain, the example first, "you", everyday words. No em dashes, no colon in a heading or a one-line blurb, and no internal codes or review terms on a page.
- **The reader knows Ruby and Rails:** a page explains only ruby-on-dspy and DSPy, never Rails basics, and never quotes our own instructions, shorthand or checks.
- **Each concept once:** one plain line at its first use, defined in the Introduction and worded the same on every page; a later page builds on an earlier one rather than presenting it as new, and each chapter adds a few new ideas.
- **Why before what:** each section opens with why the reader is there, then the concept, then the code, then only what the code can't show; setup and plumbing come after the idea they serve.
- **One idea to a paragraph,** points for a list of parts, and every sentence earns its place where it stands: no filler, no sentence that restates the code or narrates output, no recaps, triples or hedges.
- **Clean code and tests on a page:** no needless variable, conditional or comment; examples complete as people write them; one behaviour to a test, named in plain words for what a person sees.
- **Mintlify's components where they help:** `Steps` for setup, `CodeGroup` for alternatives, `Note` or `Warning` for "Good to know".
- **The look comes from Mintlify's own settings in `docs.json`,** with one exception, `docs/style.css`: it gives the site the look of Tailwind's Syntax template in ruby, and sets code in JetBrains Mono, which `docs.json`'s fonts setting cannot. Each rule hangs on a hook Mintlify documents where the site's markup carries one (`data-layout-item`, `data-component-item`). Where it doesn't, as for the sidebar's groups and links today, a rule may use Mintlify's own class names. Every rule degrades to Mintlify's look, never hides content or blocks a control, and is moved to a documented hook once the site emits one. Check the sidebar and pages against Syntax by screenshot after each Mintlify update.
- **One source for each example:** every Ruby code example on a page is a file under `docs/examples/`, which a rake task writes into the snippet the page imports, so the page shows exactly what runs. The snippets are generated and say so, and a spec fails when one is stale. Gemfile lines and shell commands are setup steps, written on the page.
- **Every example runs, offline:** a spec runs each one on `DSPyRb::DummyLM`'s scripted answers, and fails when it raises or when what it prints differs from the output saved beside its answers, so a broken example fails `bundle exec rake` and nothing calls a model. Jev examples run on the specs' stand-in TypeSafe provider instead, which gets the request DSPy builds for Jev. A tool that needs the network or a server has a stand-in there while the page shows the real one, and nothing downloads while the specs run: data is small fixtures or files fetched beforehand.
- **Cost and budget examples** run on the specs' priced stand-in instead, so their arithmetic is checked on every run. `rake docs:live`, never part of `bundle exec rake`, checks them against a real model under a cap.
- **The Helpdesk tutorial is a Rails app in a repo of its own,** written to the standard of Rails' own "Getting Started" guide: every step a command or a whole file at its path, what you should see after it, and the app working in the browser at each chapter's end. It assumes the reader knows Ruby and Rails, so it explains only ruby-on-dspy and DSPy: no Rails basics, no generator or install output, and no sentence that only describes an output or repeats a step. Its tests run its code on `DSPyRb::DummyLM`, and it keeps Rails' default style, as `rails new` sets it up; readers may use any style. A chapter page shows the app's files as they are at the chapter's tag, copied in by one task; those copies are the app's code, linted by the app, so this repo's RuboCop leaves them out. Before a chapter is published, a fresh run that does only what its pages say must match its tag, apart from what every reader's differs in (credentials, migration timestamps), and pass its tests. A page offers the tag to compare against, never a promise that a reader's files match it. This repo holds no Rails app and no Rails gem.
- **After each chapter, an independent reader reads the whole tutorial from chapter 1,** with the Introduction and Installation, to check that coherence and flow hold and that nothing has drifted or crept in. Its findings are fixed before the chapter is published.
- **The examples' specs, helpers and fixtures follow "Where tests live".**
- **DSPy's examples, whole pages, in DSPy's order and titles:** a page of DSPy's live docs whose every example the gem runs is a page in Examples, its code in idiomatic Ruby under `docs/examples/dspy/` and its prose in our own words, never copied. A block incidental to the page's point that never runs in Ruby (a pip install, an MLflow cell, an excerpt of DSPy's source, a Python-only aside) is left out, and the page says in one line what it leaves out; a page whose point is Python-only is never ported. The page links its DSPy source and credits DSPy, and each copy of DSPy's code points to `LICENSE-DSPy`. A page with any example that waits for a gem feature is a line on the "Coming to Ruby" page naming the features, and gets its page when they ship.
- **The tutorial and the examples agree:** a Helpdesk chapter that follows a ported DSPy page links it, and both do a thing the same way.
- **Before a docs push,** `mint broken-links` passes and the pages are previewed with `mint dev`, Mintlify's CLI kept outside the repo.

## Tests and checks

- **Every behaviour starts with a test that fails first,** for its own reason.
- **Planted mistakes,** in proportion to the risk, each caught by the test meant for it. A test fails; it never hangs: bound every wait.
- **Fidelity:** the parity harness compares every request (path, all headers, body) byte for byte with hand-written DSPy, and the outputs and raw instructions, per pinned DSPy version (`spec/fixtures/golden/parity/`). Each control states how it must differ and fails for that reason.
- **No network and no paid calls in tests:** stand-in providers on 127.0.0.1.
- **`bundle exec rake` runs every suite and checker** on both sides and exits 0 with no warning. Report what it printed, never just "clean".

## Where tests live

- **Every folder holds one kind of file:** specs, helpers or data, never two. In `spec/` and `python/tests/` alike, helpers are in `support/`, data in `fixtures/`, and every other folder holds only specs (`*_spec.rb`, `test_*.py`). The files a tool needs in a folder are not a kind: `spec_helper.rb`, pytest's `conftest.py`, a package's `__init__.py`, a `.rubocop.yml`.
- **Data both sides read is in `spec/fixtures/`.** Saved request bodies are in `spec/fixtures/golden/<comparison>/<DSPy version>/`.
- **A spec sits at its subject's path:** `lib/dspy_rb/wire/facts.rb` is specced in `spec/dspy_rb/wire/facts_spec.rb`, `rakelib/wire/manifest.rb` in `spec/rakelib/wire/manifest_spec.rb`, and `python/dspy_rb/server/facts.py` in `python/tests/dspy_rb/server/test_facts.py`. A helper's own spec has the helper's path without `support/`: `spec/support/conformance/live.rb` is specced in `spec/conformance/live_spec.rb`.
- **One subject a spec file,** named by its top `describe`. Checks on the gem as a whole (its gemspec, its layers, where values live, the run's caches) are in `spec/gem/` (its Python's style in `python/tests/gem/`), and specs that follow several parts working together (a Python's life, a key in the app's environment) in `spec/integration/`, named for what they follow.
- **One helper a job,** kept once, in the folder of what shares it: what both comparisons use is in `spec/support/comparison/`.
- **DSPy's code, where a test copies it** (a docs block, a translation, a saved request), points to the one copy of DSPy's notice, `LICENSE-DSPy` at the root.

## Safety

- **Keys reach Python only through its environment,** never in a request, a log or an error; `inspect` and `to_s` hide anything key-like.
- **Stop a process only by its own pid,** never by name.
- **Versions are pinned exactly** (DSPy, gepa, LiteLLM, Python 3.12, uv), and uv's checksums are pinned in the gem, never fetched beside the download.
