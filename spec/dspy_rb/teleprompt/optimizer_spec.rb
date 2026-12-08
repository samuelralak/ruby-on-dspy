# frozen_string_literal: true

require "open3"

RSpec.describe DSPyRb::Optimizer, "compiling, by DSPy", :one_python do
  let(:optimizer) { DSPyRb::LabeledFewShot[k: 1] }

  let(:trainset) { [DSPyRb::Example[question: "What is 2+2?", answer: "4"].with_inputs(:question)] }

  it "compiles a lone predictor of each kind into a copy of its kind, a ReAct keeping its tools" do
    tools = [Support::Programs::SearchDocs.new]
    students = [
      DSPyRb::Predict["question -> answer"],
      DSPyRb::ChainOfThought["question -> answer", instructions: "Answer."],
      DSPyRb::ReAct["question -> answer", tools:]
    ]
    compiled = students.map { optimizer.compile(_1, trainset:) }

    expect(compiled.map { [_1.class, _1.demos] }).to eq(students.map { [_1.class, trainset] })
    expect([compiled[1].given_instruction, compiled.last.tools]).to eq(["Answer.", tools])
  end

  it "drops the demos a student held, as DSPy's own copy does, though the trainset is empty" do
    expect(optimizer.compile(DSPyRb::Predict["question -> answer", demos: trainset], trainset: []).demos).to eq([])
  end
end

RSpec.describe DSPyRb::Optimizer, "compiling a program that holds compiled modules", :one_python do
  include Support::Programs

  let(:trainset) { [DSPyRb::Example[question: "What is 2+2?", answer: "4"].with_inputs(:question)] }

  it "freezes a compiled module held at self, a name DSPy gives a program itself, and not the program" do
    held = compiled(Support::Programs::Inner.new)
    student = Support::Programs::Answering.new.tap { _1.instance_variable_set(:@self, held) }
    copy = DSPyRb::LabeledFewShot[k: 1].compile(student, trainset:)

    expect([copy.compiled?, copy.demos.keys]).to eq([false, %w[answer]])
  end

  it "gives demos where both sides name a predictor, a compiled module keeping its own, as DSPy does" do
    old = DSPyRb::Example[question: "Before?", answer: "old"].with_inputs(:question)
    own = DSPyRb::Predict["question -> answer", demos: [old]]
    shared = DSPyRb::ChainOfThought["question -> answer"]
    frozen = compiled(Support::Programs::Holding.new(own, shared, own))
    student = Support::Programs::Holding.new(frozen, shared, DSPyRb::Predict["question -> answer"])
    copy = DSPyRb::LabeledFewShot[k: 1].compile(student, trainset:)

    expect(copy.demos).to eq("thought.predict" => trainset, "plain" => trainset)
    expect(copy.instance_variable_get(:@inner).demos).to eq("inner" => [old], "thought.predict" => trainset)
  end
end

RSpec.shared_context "with a ReAct on photos, its tool giving a pictured Prediction" do
  let(:photo) { DSPyRb::Image.from_path(File.join(Support::ROOT, "spec", "fixtures", "media", "photo.png")) }

  let(:shelf) do
    pictured = DSPyRb::Prediction[pic: photo, note: "a shelf"]

    Class.new(DSPyRb::Tool) do
      tool_name "shelf"

      define_method(:call) { pictured }
    end
  end

  around { |example| DSPyRb.context(lm: Support.openai, &example) }

  before do
    calls = ->(name, args = {}) { { next_thought: ".", tool_calls: { tool_calls: [{ name:, args: }] } } }

    Support.script({ match: "a shelf", fields: calls["submit", { answer: "A mug." }] }, { fields: calls["shelf"] })
  end

  # The demos `optimizer` compiles on two photos.
  def demos(optimizer, compiling)
    trainset = ["A mug.", "A cup."].map { DSPyRb::Example[photo:, answer: _1].with_inputs(:photo) }
    agent = DSPyRb::ReAct[Support::Programs::Looking, tools: [shelf.new], max_iters: 2]

    optimizer.compile(agent, trainset:, **compiling).demos
  end

  # A demo's photo, and the picture its history's tool gave, where it has a history.
  def pictures(demo)
    return [demo[:photo]] unless demo.key?(:history)

    results = demo[:history].messages.first.dig("tool_calls", "tool_call_results", "tool_call_results")

    [demo[:photo], *results.map { _1["value"].pic }]
  end
end

RSpec.describe DSPyRb::Optimizer, "compiling a ReAct on photos, its tool's Prediction pictured", :one_python, :quiet do
  include_context "with a ReAct on photos, its tool giving a pictured Prediction"

  metric = ->(example, prediction, *) { example[:answer] == prediction&.answer ? 1.0 : 0.0 }
  reflection = DSPyRb::DummyLM[{ "current_instruction" => { new_instruction: "Look." } }]

  # Its labeled demos off, since it picks one of its demos at random (teleprompt/teleprompt_optuna.py:54).
  optuna = DSPyRb::BootstrapFewShotWithOptuna[metric:, num_candidate_programs: 1, max_labeled_demos: 0]

  # Each optimizer, its compile's options, and how many photos DSPy's compile leaves in its demos.
  {
    DSPyRb::LabeledFewShot[k: 1] => [{}, 1],
    DSPyRb::BootstrapFewShot[metric:, max_labeled_demos: 0] => [{}, 2],
    DSPyRb::BootstrapFewShotWithRandomSearch[metric:, num_candidate_programs: 1] => [{}, 0],
    optuna => [{ max_demos: 1 }, 2],
    DSPyRb::MIPROv2[metric:, auto: nil, num_candidates: 2] => [{ num_trials: 1, minibatch: false }, 0],
    DSPyRb::SIMBA[metric:, bsize: 1, num_candidates: 2, max_steps: 1] => [{}, 0],
    DSPyRb::GEPA[metric:, reflection_lm: reflection, max_metric_calls: 4, reflection_minibatch_size: 1] => [{}, 0]
  }.each do |optimizer, (compiling, pictured)|
    it "compiles by #{optimizer.class.name.delete_prefix("DSPyRb::")} on photos, #{pictured} of them in its demos" do
      expect(demos(optimizer, compiling).flat_map { pictures(_1) }).to eq([photo] * pictured)
    end
  end
end

RSpec.describe DSPyRb::Optimizer, "given what it cannot compile" do
  it "refuses a misspelled option, one its compile does not take, or a student that is no program, naming each" do
    optimizer = DSPyRb::LabeledFewShot[]

    expect { DSPyRb::LabeledFewShot[kk: 2] }.to raise_error(DSPyRb::Error, "DSPyRb::LabeledFewShot takes no kk")

    expect { optimizer.compile(DSPyRb::Predict["q -> a"], trainset: [], valset: []) }
      .to raise_error(DSPyRb::Error, "DSPyRb::LabeledFewShot#compile takes no valset")

    expect { optimizer.compile("a secret", trainset: []) }.to raise_error(
      DSPyRb::Error,
      "DSPyRb::LabeledFewShot#compile compiles a DSPyRb::Predict, its kinds or a Module, not a String"
    )
  end

  it "refuses a valset row with an input name DSPy reserves, sending nothing" do
    reserved = [DSPyRb::Example[question: "?", lm: "x"].with_inputs(:question, :lm)]
    reason = "DSPyRb::GEPA#compile's valset's example 0 takes no input named lm: DSPy reserves that name"

    expect { DSPyRb::GEPA[metric: ->(*) { 1.0 }].compile(DSPyRb::Predict["q -> a"], trainset: [], valset: reserved) }
      .to raise_error(DSPyRb::Error, reason)
  end
end

RSpec.describe DSPyRb::Optimizer, "given a Ruby metric made from one of DSPy's", :one_python, :quiet do
  it "calls it back as Ruby's, never sending it as DSPy's" do
    halved = Class.new(DSPyRb::Metric) { define_method(:call) { |*| 0.5 } }.answer_exact_match
    lm = DSPyRb::DummyLM[{ "current_instruction" => { new_instruction: "Add." }, "2+2" => { answer: "4" } }]
    trainset = [DSPyRb::Example[question: "What is 2+2?", answer: "4"].with_inputs(:question)]
    gepa = DSPyRb::GEPA[metric: halved, reflection_lm: lm, max_metric_calls: 2, track_stats: true]

    expect(DSPyRb.context(lm:) { gepa.compile(DSPyRb::Predict["question -> answer"], trainset:) }.detailed_results)
      .to include(val_aggregate_scores: [0.5])
  end
end

RSpec.describe DSPyRb::Optimizer, "and the wire" do
  it "lists each optimizer's options and its compile's, all a compile request takes, and nothing else" do
    optimizers = described_class.subclasses

    expect([DSPyRb::Wire::OPTIMIZER_OPTIONS, DSPyRb::Wire::COMPILE_OPTIONS])
      .to match([match_array(optimizers.map { _1::OPTIONS }), match_array(optimizers.map { _1::COMPILING })])
  end
end

RSpec.describe DSPyRb::Optimizer, "against DSPy's own signatures" do
  # GEPA's, left out and so refused: its proposers are Python code, and its run tracking is a vendor's.
  let(:left_out) { %w[instruction_proposer code_proposer use_wandb wandb_api_key wandb_init_kwargs use_mlflow] }

  # A struct's keys as DSPy's parameters: "required", or the default its meta records, None where it records none.
  def described(struct, taken = [])
    keys = struct.schema.keys.reject { %i[name none].include?(_1.name) }
    given = keys.to_h { [_1.name, _1.required? ? "required" : { "default" => _1.type.meta[:dspy_default] }] }

    taken.to_h { [_1, "required"] }.merge(given).transform_keys(&:to_s)
  end

  it "mirrors each optimizer and its compile: names, required options, defaults and kinds, none added or removed" do
    # Each parameter but self: "required", its default, or its kind where Python cannot pass it by its name.
    signatures = <<~PYTHON
      import inspect, json
      from dspy_rb.server.optimization import OPTIMIZERS
      named = (inspect.Parameter.POSITIONAL_OR_KEYWORD, inspect.Parameter.KEYWORD_ONLY)
      taken = lambda p: p.kind.name if p.kind not in named else "required" if p.default is p.empty else {"default": p.default}
      described = lambda method: {n: taken(p) for n, p in inspect.signature(method).parameters.items() if n != "self"}
      print(json.dumps({n: [c.__name__, described(c.__init__), described(c.compile)] for n, c in OPTIMIZERS.items()}, default=repr))
    PYTHON
    python, status = Open3.capture2(DSPyRb::Setup::Environment.python, "-I", "-c", signatures)
    taken = described_class.instance_method(:compile).parameters.first(2).map(&:last)

    ruby = described_class.subclasses.to_h do |made|
      named = [made.name.delete_prefix("DSPyRb::"), described(made::OPTIONS), described(made::COMPILING, taken)]

      [made::OPTIONS.schema.key(:name).type.values.first, named]
    end

    dspy = JSON.parse(python).transform_values { |made, init, compile| [made, init.except(*left_out), compile] }

    expect(status).to be_success
    expect(ruby).to eq(dspy)
  end
end

RSpec.describe DSPyRb::Optimizer, "given nil for an option" do
  it "leaves DSPy's default, or gives DSPy's None for a name its struct's none takes, made and compiled alike" do
    stub_const(
      "Seeded",
      Class.new(DSPyRb::Wire::Shape) do
        attribute :name, kind_type("labeled_few_shot")
        attribute? :k, DSPyRb::Wire::Types::Strict::Integer
        attribute? :seed, DSPyRb::Wire::Types::Strict::Integer
        attribute? :none, DSPyRb::Wire::Types::Strict::Array.of(DSPyRb::Wire::Types::Strict::String.enum("seed"))
      end
    )
    stub_const("DSPyRb::LabeledFewShot::OPTIONS", Seeded)
    stub_const("DSPyRb::LabeledFewShot::COMPILING", Seeded)
    allow(DSPyRb::Execution::Optimization).to receive(:new).and_return(spy)

    DSPyRb::LabeledFewShot[k: nil, seed: nil].compile(DSPyRb::Predict["q -> a"], trainset: [], k: nil, seed: nil)

    none = have_attributes(to_h: { name: "labeled_few_shot", none: ["seed"] })

    expect(DSPyRb::Execution::Optimization).to have_received(:new).with(none, none, any_args)
  end
end

RSpec.describe DSPyRb::Optimizer, "compiling a predictor holding a DummyLM's list", :one_python, :quiet do
  it "has its teacher answer from that list, as DSPy's teacher keeps its LM" do
    script({ fields: { answer: "In force." } })

    own = DSPyRb::DummyLM[[{ answer: "4" }]]
    trainset = [DSPyRb::Example[question: "2+2?", answer: "4"].with_inputs(:question)]
    metric = ->(gold, predicted, _ = nil) { gold.answer == predicted.answer }
    student = DSPyRb::Predict["question -> answer", lm: own]
    compiled = DSPyRb::BootstrapFewShot[metric:, max_labeled_demos: 0].compile(student, trainset:)

    expect([compiled.demos.map(&:answer), own.next_index, recorded]).to eq([["4"], nil, []])
  end
end

RSpec.describe DSPyRb::Optimizer, "bootstrapping a predictor holding an LM of its own", :one_python, :quiet do
  it "runs its teacher on teacher_settings' LM, as DSPy's reset copy does, and gives the copy its own LM back" do
    own = DSPyRb::DummyLM[{ "2+2" => { answer: "Own." } }]
    taught = DSPyRb::DummyLM[{ "2+2" => { answer: "4" } }]
    trainset = [DSPyRb::Example[question: "2+2?", answer: "4"].with_inputs(:question)]
    metric = ->(gold, predicted, _ = nil) { gold.answer == predicted.answer }
    student = DSPyRb::Predict["question -> answer", lm: own]
    compiled = DSPyRb::BootstrapFewShot[metric:, teacher_settings: { lm: taught }].compile(student, trainset:)

    expect([compiled.demos.map(&:to_h), compiled.lm]).to eq([[{ augmented: true, question: "2+2?", answer: "4" }], own])
  end
end

RSpec.describe DSPyRb::Optimizer, "compiling a Module whose steps hold LMs of their own", :one_python, :quiet do
  let(:query) { DSPyRb::DummyLM[{ "question" => { query: "Sum." } }] }

  let(:answer) { DSPyRb::DummyLM[{ "query" => { plan: "Add.", answer: "4" } }] }

  let(:trainset) { %w[1+3 2+2].map { DSPyRb::Example[question: "#{_1}?", answer: "4"].with_inputs(:question) } }

  # Each scores candidates made from DSPy's reset copies (random_search.py:83, teleprompt_optuna.py:49).
  {
    DSPyRb::BootstrapFewShotWithRandomSearch => [{ num_candidate_programs: 1 }, {}],
    DSPyRb::BootstrapFewShotWithOptuna => [{ num_candidate_programs: 1 }, { max_demos: 1 }]
  }.each do |optimizer, (options, compiling)|
    it "scores #{optimizer.name.delete_prefix("DSPyRb::")}'s candidates on the LM in force, and gives each its own" do
      script({ fields: { query: "In force.", plan: "In force.", answer: "In force." } })

      seen = []

      metric = lambda do |gold, predicted, _ = nil|
        seen << predicted.answer
        gold.answer == predicted.answer
      end

      program = Support::Programs::Routed.new(query, answer)
      compiled = optimizer[metric:, **options].compile(program, trainset:, **compiling)

      expect([seen.uniq, compiled.named_predictors.map { _2.lm }]).to eq([["In force."], [query, answer]])
      expect(recorded).not_to be_empty
    end
  end
end
