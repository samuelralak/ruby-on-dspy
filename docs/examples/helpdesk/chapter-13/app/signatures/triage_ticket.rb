class TriageTicket < DSPyRb::Signature
  CATEGORIES = %w[ billing shipping returns account bug other ]

  instructions "Triage a customer's support ticket for the support team."

  input :subject, String
  input :body, String

  output :category,
         DSPyRb::Types::Literal[*CATEGORIES],
         desc: "billing for charges, payments, refunds, invoices and subscriptions; " \
               "shipping for getting an order to the customer, including where we deliver, tracking " \
               "and anything missing from the parcel; " \
               "returns for sending items back once they've arrived, and items that are damaged, faulty or wrong; " \
               "account for signing in, and the customer's own account and its settings; " \
               "bug for the site or the app not working as it should, including showing data it shouldn't; " \
               "other for anything else, such as questions about products, special requests and thanks"
  output :urgent,
         DSPyRb::Types::Boolean,
         desc: "Needs a reply today: without one, the customer is blocked, loses money or a deadline, " \
               "or has their data or safety at risk. A wrong or extra charge we took is urgent even if it was " \
               "taken once and has stopped; a refund still to come can wait"
end
