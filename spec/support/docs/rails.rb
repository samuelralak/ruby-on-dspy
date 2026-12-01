# frozen_string_literal: true

module Docs
  # Rails' application, as much as a page's initializer reads, for a repo that holds no Rails gem.
  module Rails
    def self.application
      Application
    end

    # The app, by its credentials.
    module Application
      def self.credentials
        Credentials
      end
    end

    # Credentials with no key stored, as a missing key reads nil in Rails: a docs run's key is in the environment.
    module Credentials
      def self.openai_api_key
        nil
      end
    end
  end
end
