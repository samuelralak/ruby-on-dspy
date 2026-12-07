# frozen_string_literal: true

RSpec.describe DSPyRb::Tool, "as it is declared" do
  it "is named for its class in snake case, as DSPy names a function, unless given a name" do
    stub_const("Tools::WikipediaSearch", Class.new(described_class))
    stub_const("HTTPGet", Class.new(described_class))

    named = Class.new(described_class) { tool_name "search_docs" }

    expect([Tools::WikipediaSearch, HTTPGet, named].map(&:tool_name)).to eq(%w[wikipedia_search http_get search_docs])
    expect { Class.new(described_class).tool_name }.to raise_error(DSPyRb::Error, /give it with tool_name/)
  end

  it "describes itself for Python: its name, its description as written, and each argument with its type and default" do
    expect(Support::Programs::SearchDocs.description.to_h).to eq(
      name: "search_docs",
      desc: "Search the docs.\n\n    Use it before answering.",
      args: [
        { name: "query", type: "str", required: true },
        { name: "limit", type: "int", desc: "how many passages", required: false, default: 5 },
        { name: "raw", required: true }
      ]
    )
  end
end

RSpec.describe DSPyRb::Tool, "with defaults" do
  it "keeps a nil default as no default, and its declared defaults for the arguments DSPy may leave out" do
    noted = Class.new(described_class) do
      tool_name "noted"
      arg :note, DSPyRb::Types::Optional[String], default: nil
      arg :tags, DSPyRb::Types::List[String], default: ["a"]
    end

    expect(noted.arguments.map(&:to_h)).to eq(
      [
        { name: "note", type: "Optional[str]", required: false },
        { name: "tags", type: "list[str]", required: false, default: ["a"] }
      ]
    )
    expect(noted.defaults).to eq(note: nil, tags: ["a"])
    expect(noted.defaults[:tags]).to be_frozen
  end
end

RSpec.describe DSPyRb::Tool, "checked" do
  it "refuses a call that does not take each declared argument as a required keyword: a default lives in arg alone" do
    optional = Class.new(described_class) do
      tool_name "optional"
      arg :limit, Integer, default: 5

      def call(limit: 5)
        limit
      end
    end

    undeclared = Class.new(described_class) do
      tool_name "undeclared"

      def call(extra:)
        extra
      end
    end

    expect { optional.description }.to raise_error(DSPyRb::Error, /\Aoptional#call takes each declared .*\(limit:\)/)
    expect { undeclared.description }.to raise_error(DSPyRb::Error, /\Aundeclared#call takes each declared argument/)
  end
end

RSpec.describe DSPyRb::Tool, "declared wrongly" do
  it "refuses an argument declared twice or of no name DSPy takes, a default JSON cannot carry, a desc of no text" do
    stub_const("LookUp", Class.new(described_class) { arg :query })

    expect { LookUp.arg(:query) }.to raise_error(DSPyRb::Error, "LookUp.arg takes no second argument named query")

    expect { LookUp.arg(:"no name") }.to raise_error(
      DSPyRb::Error,
      "LookUp.arg takes a name of letters, digits and underscores, not starting with a digit"
    )

    expect { LookUp.arg(:at, Time) }.to raise_error(DSPyRb::Error, /\ALookUp\.arg takes a type that is .* not Time\z/)

    expect { LookUp.arg(:at, default: Time.at(0)) }
      .to raise_error(DSPyRb::Error, "LookUp.arg's default is a Time, which JSON cannot carry")

    expect { LookUp.desc(1) }.to raise_error(DSPyRb::Error, "LookUp.desc takes text, not an Integer")
  end

  it "refuses to be called with no call of its own, naming its class" do
    stub_const("LookUp", Class.new(described_class))

    expect { LookUp.new.call }.to raise_error(DSPyRb::Error, "LookUp defines no call")
  end

  it "names a subclass of no name as Ruby prints it" do
    unnamed = Class.new(described_class)

    expect { unnamed.desc(1) }.to raise_error(DSPyRb::Error, /\A#<Class:0x\h+>\.desc takes text, not an Integer\z/)
    expect { unnamed.new.call }.to raise_error(DSPyRb::Error, "#{unnamed} defines no call")
  end
end

RSpec.describe DSPyRb::Tool, "given an argument holding a History" do
  it "refuses it at any depth, as DSPy would read it from the model's text" do
    stub_const("LookUp", Class.new(described_class))

    expect { LookUp.arg(:thread, DSPyRb::Types::List[DSPyRb::Types::History]) }.to raise_error(
      DSPyRb::Error,
      "LookUp.arg takes no History, which a Ruby tool would get as a plain Hash: declare a Dict"
    )

    expect { LookUp.arg(:kind, DSPyRb::Types::Literal["dspy.History", "x"]) }.not_to raise_error
  end
end

RSpec.describe DSPyRb::Tool, "given an argument holding a decision" do
  it "refuses a Noul, Score or Choice at any depth, declared or bare, and takes a Literal" do
    stub_const("Route", Class.new(described_class))

    refusals = [
      DSPyRb::Types::Noul,
      DSPyRb::Types::List[DSPyRb::Types::Score["Low", "High"]],
      DSPyRb::Types::Optional[DSPyRb::Types::Choice["billing" => "Payment"]]
    ].map.with_index do |type, index|
      Route.arg(:"given_#{index}", type)
    rescue DSPyRb::Error => e
      e.message
    end

    refusal = "Route.arg takes no Noul, Score or Choice, which a Ruby tool would get as a plain Hash: declare a Dict"

    expect(refusals).to eq([refusal] * 3)
    expect { Route.arg(:step, DSPyRb::Types::Literal["escalate -> on-call"]) }.not_to raise_error
  end
end

RSpec.describe DSPyRb::Tool, "given an argument holding media" do
  it "refuses it, told by its type, never its text" do
    stub_const("LookUp", Class.new(described_class))

    expect { LookUp.arg(:photos, DSPyRb::Types::Dict[String, DSPyRb::Types::Image]) }.to raise_error(
      DSPyRb::Error,
      "LookUp.arg takes no Image, Audio or File, which DSPy would read from the model's text"
    )
  end
end

RSpec.describe DSPyRb::Tool, "given a declaration it cannot take" do
  it "refuses an argument's desc of no text, or a name of none, naming the declaration" do
    stub_const("LookUp", Class.new(described_class))

    expect { LookUp.arg(:limit, desc: 3) }.to raise_error(DSPyRb::Error, "LookUp.arg cannot take desc as given")
    expect { LookUp.tool_name("") }.to raise_error(DSPyRb::Error, "LookUp.tool_name cannot take the value given")
  end
end

RSpec.describe DSPyRb::Tool, "subclassed" do
  it "passes its arguments and description to a subclass, which takes a name of its own" do
    stub_const("NarrowSearch", Class.new(Support::Programs::SearchDocs))

    expect([NarrowSearch.tool_name, NarrowSearch.desc, NarrowSearch.arguments.map(&:name)])
      .to eq(["narrow_search", Support::Programs::SearchDocs.desc, %w[query limit raw]])
  end
end

RSpec.describe DSPyRb::Tool, "checked as Python takes a function" do
  it "refuses a call that takes an argument by its place, which DSPy never gives one" do
    required = Class.new(described_class) do
      tool_name "required"
      arg :query

      def call(extra, query:)
        [extra, query]
      end
    end

    optional = Class.new(described_class) do
      tool_name "optional"
      arg :query

      def call(extra = 1, query:)
        [extra, query]
      end
    end

    expect { required.description }.to raise_error(DSPyRb::Error, /\Arequired#call takes each declared argument/)
    expect { optional.description }.to raise_error(DSPyRb::Error, /\Aoptional#call takes each declared argument/)
  end

  it "refuses an argument named as a Python keyword, which no Python function takes, and takes a soft keyword" do
    stub_const("LookUp", Class.new(described_class))

    expect { LookUp.arg(:from) }
      .to raise_error(DSPyRb::Error, "LookUp.arg takes no argument named from, a Python keyword")

    expect { LookUp.arg(:class) }.to raise_error(DSPyRb::Error, /named class, a Python keyword/)
    expect(LookUp.arg(:match).last.name).to eq("match")
  end
end

RSpec.describe DSPyRb::Tool, "read back from DSPy", :one_python do
  it "gives DSPy's own JSON schema of its arguments, and DSPy's own text for it" do
    tool = Support::Programs::SearchDocs.new
    args = {
      query: { "type" => "string" },
      limit: { "type" => "integer", "default" => 5, "description" => "how many passages" },
      raw: {}
    }

    expect(tool.args).to eq(args)
    expect(tool.text).to start_with("search_docs, whose description is <desc>Search the docs.        Use it before")
  end
end
