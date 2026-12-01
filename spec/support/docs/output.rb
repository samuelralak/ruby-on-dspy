# frozen_string_literal: true

module Docs
  # What a docs example prints, as two runs of it compare: a Logger line's time and process id change on every run.
  module Output
    LOGGED_AT = /\[\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{6} #\d+\]/

    module_function

    def masked(text)
      text.gsub(LOGGED_AT, "[time #pid]")
    end
  end
end
