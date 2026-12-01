# frozen_string_literal: true

module Docs
  # An app's accounts and their help center articles, as its database gives them, kept in memory for a page's tool.
  module Records
    @lock = Mutex.new
    @searches = []

    class << self
      # Each search made, by the account it was made for and its word.
      def searched(account, word)
        @lock.synchronize { @searches << [account, word] }
      end

      def searches
        @lock.synchronize { @searches.dup }
      end

      def reset
        @lock.synchronize { @searches.clear }
      end
    end

    # Each account's articles: two of the tutorial's (db/seeds.rb at chapter-7), and one of Acme's own.
    ARTICLES = {
      "Acme" => [
        {
          id: 1,
          title: "Refunds for double charges",
          body: "If you were charged twice for one order, we refund the extra charge to your card within 5 business " \
                "days."
        },
        {
          id: 2,
          title: "Delivery times",
          body: "Orders arrive in 3 to 5 business days. Track your parcel from the link in your shipping email."
        },
        {
          id: 3,
          title: "Acme's double charges",
          body: "If Acme charged you twice, we refund the extra charge the same day."
        }
      ]
    }.freeze

    # An account, found by its name as Active Record's `find_by!` finds one.
    class Account
      extend Dry::Initializer

      param :name

      def self.find_by!(name:)
        new(name)
      end

      def articles
        Articles.new(ARTICLES.fetch(name, []), account: name)
      end
    end

    # A query on articles: the tutorial's `mentioning` scope, then Active Record's `limit` and `as_json` with `only:`.
    class Articles
      extend Dry::Initializer

      param :rows
      option :account

      def mentioning(word)
        Records.searched(account, word)

        Articles.new(rows.select { mentions?(_1, word) }, account:)
      end

      def limit(count)
        Articles.new(rows.first(count), account:)
      end

      # Each record as a Hash of its named columns, keyed by their names as strings.
      def as_json(only:)
        rows.map { |row| row.slice(*only).transform_keys(&:to_s) }
      end

      private

      # One LIKE on title or body, which SQLite matches whatever the case.
      def mentions?(row, word)
        [row[:title], row[:body]].any? { _1.downcase.include?(word.downcase) }
      end
    end
  end
end
