# frozen_string_literal: true

agent = DSPyRb::ReAct["question -> answer", tools: [SearchArticles.new], max_iters: 3]
account = Account.find_by!(name: "Acme")

Current.set(account:) do
  DSPyRb.context(around: ->(&run) { Current.set(account:, &run) }) do
    puts agent.call(question: "Can I get my money back for a double charge?").answer
  end
end
