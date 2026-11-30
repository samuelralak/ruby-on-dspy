class SuggestReply < DSPyRb::Signature
  instructions "Write a reply to a customer's support ticket, for a support agent to check and send. " \
               "Use only what the help center's articles say."

  input :subject, String
  input :body, String

  output :reply, String
  output :article_ids, DSPyRb::Types::List[Integer], desc: "The ids of the articles the reply is based on"
end
