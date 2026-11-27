# Writing code here

The standards every change keeps to, for people and AI agents alike. `bundle exec rake` checks them on both sides.

## Ruby

- **Directories by concern:** one concern per file, its path its namespace (`runtime/channel.rb` holds
  `DSPyRb::Runtime::Channel`; `errors.rb` the whole error tree). Public classes sit at the top of `lib/dspy_rb/`
  under DSPy's names. No single-file directories, no pass-through files.
- **Objects with dependencies** `extend Dry::Initializer`: typed `param` and `option`, private readers, and the state an
  instance needs from birth as a default. Derive what can be derived with a method. Never write `initialize`; the
  `DSPyRb/HandWrittenInitialize` cop refuses one outside an exception class, which keeps it only to set its message.

  ```ruby
  class Collector
    extend Dry::Initializer

    param :names, Wire::Types::Strict::Hash
    param :parent, Wire::Types.Instance(Collector).optional, default: proc {}, reader: :private
    option :lock, default: proc { Mutex.new }, reader: :private

    def root = parent ? parent.root : self
  end
  ```

- **Values** are `Dry::Struct` with a strict schema. Settings are declared once, with dry-configurable.
- **Public classes that take options** are strict structs with a `Type[...]` constructor, since dry-initializer
  ignores an undeclared option (its `builders/signature.rb` ends every signature in `*, **options`).
- **One property per line** in a multi-line array, hash, argument list or parameter list (RuboCop's Layout cops).
- **No `eval`** of any kind, and nothing written to dodge a cop.

## Python

- The same rules: one concern per module, dataclasses for values and objects alike, full type hints. No class
  writes `__init__` outside an exception: state is a field with a default factory, and opening a resource is a named
  class method (`tests/test_style.py` checks it).
- ruff format, and ruff with every rule; mypy and pyright strict. DSPy's missing types go in `python/typings/`,
  checked with stubtest.
- ruff leaves out only what no code can satisfy, each with its reason in `pyproject.toml`: D203 and D213, the
  halves of pairs ruff cannot enforce together; in `tests/`, S101 (pytest's `assert` is how a test checks) and S603
  (the tests start their own children); in `typings/`, the library's own names and the `Any` DSPy returns.
- COM812 runs in a step of its own before formatting, since `ruff format` warns while it is selected: format with
  `uv run ruff check --select COM812 --fix . && uv run ruff format .`.
- The wire's definition is generated from the Ruby structs: change a struct, then run `bundle exec rake wire`.

## Both sides

- **Docs:** one short line for each class and module, and in Python each public function.
- **Comments** only for a reason the code cannot show, a DSPy quirk with its file and line, or a safety rule: one
  short line each.
- **Empty lines** around each block statement, after each group of local assignments, and between a method's
  logical steps (`DSPyRb/EmptyLinesBetweenSteps`; `tests/test_style.py` for Python).
- **A commented statement stands apart:** among declarations or steps, one with a comment above it has an empty line
  above that comment, and uncommented ones stay together, as `runtime/child.rb`'s options do.
- **Zero offenses,** with the cause fixed. Never disable a cop or rule or raise a Metrics limit; a `noqa` names its
  reason.
