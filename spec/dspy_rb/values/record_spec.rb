# frozen_string_literal: true

RSpec.describe DSPyRb::Types::Record do
  let(:contact) { Support::Records::Contact }

  let(:tagged) { Class.new(described_class) { field :tags, DSPyRb::Types::Dict[String, Float], desc: +"Labels", default: { a: 1 } } }

  it "makes each value its field's type, as pydantic does: a Hash its record, an Integer a Float, defaults filled" do
    made = contact.new("name" => "Ana", "stars" => 4, "urgency" => "high", "addresses" => [{ "city" => "Austin" }])

    expect(made.addresses).to eq([Support::Records::Address.new(city: "Austin", zip: "00000")])
    expect([made.stars, made.email, tagged.new.tags]).to eql([4.0, nil, { "a" => 1.0 }])
  end

  it "refuses a key it doesn't declare and a value of another type, as its strict schema does" do
    expect { contact.new(name: "Ana", stars: 4, urgency: "high", id: 7) }.to raise_error(Dry::Struct::Error, /:id/)
    expect { contact.new(name: "Ana", stars: "4", urgency: "high") }.to raise_error(Dry::Struct::Error, /:stars/)
    expect { contact.new(name: "Ana", stars: 4, urgency: "mid") }.to raise_error(Dry::Struct::Error, /:urgency/)
  end

  it "refuses a field named as pydantic reserves, or as a reader would hide" do
    %i[_id model_config model_dump_json].each do |name|
      expect { Class.new(described_class) { field name, String } }.to raise_error(DSPyRb::Error, /named #{name}: /)
    end

    expect { Class.new(described_class) { field :hash, String } }.to raise_error(DSPyRb::Error, /hidden by .*#hash/)
  end

  it "gives each field as declared, frozen, so no reader changes a later record's default" do
    tags = tagged.fields.first

    expect(tags).to have_attributes(name: "tags", desc: "Labels", required: false, default: { a: 1 })
    expect([tags, tags.desc, tags.default, tagged.new.tags].map(&:frozen?)).to eq([true, true, true, false])
  end
end

RSpec.describe DSPyRb::Types::Record, "found by a mark's name" do
  it "gives the record class of that name, and refuses any name no record class is held under" do
    stub_const("Support::Pending", Module.new { autoload :Record, "/no/such/file" })
    stub_const("Support::Records::FlightDate", Module.new)
    answering = stub_const("Support::Answering", Module.new)

    %i[const_defined? const_get].each { answering.define_singleton_method(_1) { |*| Support::Records::Contact } }

    expect(described_class.class_named("Support::Records::Contact")).to equal(Support::Records::Contact)

    %w[File Support::Pending::Record Support::Answering::Contact Support::Records::FlightDate DSPyRb::Values::Record]
      .each { |name| expect { described_class.class_named(name) }.to raise_error(DSPyRb::Error, /class is gone/) }
  end

  it "loads the class a record's name holds again while a code reload has it unloaded" do
    hide_const("Support::Records::FlightDate")

    # Loaded again after each reload, as Rails loads an app's file.
    Dir.mktmpdir do |folder|
      file = File.join(folder, "flight_date.rb")

      File.write(file, "class Support::Records::FlightDate < DSPyRb::Types::Record\nend\n")
      Support::Records.autoload(:FlightDate, file)

      expect(described_class.class_named("Support::Records::FlightDate")).to equal(Support::Records::FlightDate)
    end

    Support::Records.send(:remove_const, :FlightDate)
  end
end
