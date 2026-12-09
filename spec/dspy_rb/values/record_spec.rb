# frozen_string_literal: true

RSpec.describe DSPyRb::Types::Record do
  let(:contact) { Support::Records::Contact }

  it "makes each value its field's type, as pydantic does: a Hash its record, an Integer a Float, defaults filled" do
    made = contact.new("name" => "Ana", "stars" => 4, "urgency" => "high", "addresses" => [{ "city" => "Austin" }])

    expect(made.to_h).to eq(
      name: "Ana",
      email: nil,
      stars: 4.0,
      addresses: [{ city: "Austin", zip: "00000" }],
      urgency: "high"
    )
    expect([made.stars.class, made.addresses.first.class]).to eq([Float, Support::Records::Address])
    expect(Class.new(described_class) { field :stars, Float, default: 4 }.new.stars).to eql(4.0)
    expect(Class.new(described_class) { field :tags, DSPyRb::Types::Dict[String, Integer] }.new(tags: { a: 1 }).tags)
      .to eq("a" => 1)
  end

  it "refuses a key it doesn't declare and a value of another type, as its strict schema does" do
    expect { contact.new(name: "Ana", stars: 4, urgency: "high", id: 7) }.to raise_error(Dry::Struct::Error, /:id/)
    expect { contact.new(name: "Ana", stars: "4", urgency: "high") }.to raise_error(Dry::Struct::Error, /:stars/)
    expect { contact.new(name: "Ana", stars: 4, urgency: "mid") }.to raise_error(Dry::Struct::Error, /:urgency/)
  end
end

RSpec.describe DSPyRb::Types::Record, "declaring fields" do
  it "refuses a field named as pydantic reserves, or as a reader would hide" do
    %i[_id model_config model_dump_json].each do |name|
      expect { Class.new(described_class) { field name, String } }.to raise_error(DSPyRb::Error, /named #{name}: /)
    end

    expect { Class.new(described_class) { field :hash, String } }.to raise_error(DSPyRb::Error, /hidden by .*#hash/)
  end

  it "gives each field as declared, frozen, so no reader changes a later record's default" do
    tagged = Class.new(described_class) { field :tags, DSPyRb::Types::List[String], desc: +"Labels", default: ["new"] }
    tags = tagged.fields.first

    expect(tags).to have_attributes(name: "tags", desc: "Labels", required: false, default: ["new"])
    expect([tags, tags.desc, tags.default, tagged.new.tags].map(&:frozen?)).to eq([true, true, true, false])
  end
end

RSpec.describe DSPyRb::Types::Record, "found by a mark's name" do
  let(:contact) { Support::Records::Contact }

  it "gives the record class of that name, and refuses any name no record class was made under" do
    stub_const("Support::Pending", Module.new { autoload :Record, "/no/such/file" })
    answering = stub_const("Support::Answering", Module.new)

    %i[const_defined? const_get].each { answering.define_singleton_method(_1) { |*| Support::Records::Contact } }

    expect(described_class.class_named("Support::Records::Contact")).to equal(contact)

    refused = %w[File Support::Pending::Record Support::Answering::Contact DSPyRb::Values::Record Support::Nobody]

    refused.each do |name|
      expect { described_class.class_named(name) }.to raise_error(DSPyRb::Error, /class is gone/)
    end
  end
end

RSpec.describe DSPyRb::Types::Record, "found across a code reload" do
  it "loads the class a record's name holds again while a reload has it unloaded, else the constant loaded there" do
    hide_const("Support::Records::FlightDate")

    # Loaded again after each reload, as Rails loads an app's file.
    Dir.mktmpdir do |folder|
      file = File.join(folder, "flight_date.rb")

      File.write(file, "class Support::Records::FlightDate < DSPyRb::Types::Record\n  field :day, Integer\nend\n")
      load(file)
      old = Support::Records::FlightDate

      Support::Records.send(:remove_const, :FlightDate)
      Support::Records.autoload(:FlightDate, file)

      expect(described_class.class_named("Support::Records::FlightDate")).not_to equal(old)
    end

    Support::Records.send(:remove_const, :FlightDate)
    stub_const("Support::Records::FlightDate", Module.new)

    expect { described_class.class_named("Support::Records::FlightDate") }
      .to raise_error(DSPyRb::Error, /class is gone/)
  end
end
