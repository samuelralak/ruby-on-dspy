# frozen_string_literal: true

begin
  Class.new(DSPyRb::Signature) do
    input :damage, String
    output :sketch, DSPyRb::Types::Image
  end
rescue DSPyRb::Error => e
  puts e.class
end
