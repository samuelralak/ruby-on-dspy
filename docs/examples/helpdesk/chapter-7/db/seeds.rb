# This file should ensure the existence of records required to run the application in every environment (production,
# development, test). The code here should be idempotent so that it can be executed at any point in every environment.
# The data can then be loaded with the bin/rails db:seed command (or created alongside the database with db:setup).
#
# Example:
#
#   ["Action", "Comedy", "Drama", "Horror"].each do |genre_name|
#     MovieGenre.find_or_create_by!(name: genre_name)
#   end

articles = {
  "Refunds for double charges" =>
    "If you were charged twice for one order, we refund the extra charge to your card within 5 business days.",
  "How long refunds take" =>
    "Once we approve a refund, your bank shows it within 5 to 10 business days.",
  "Delivery times" =>
    "Orders arrive in 3 to 5 business days. Track your parcel from the link in your shipping email.",
  "Returns and exchanges" =>
    "You can return or exchange an item within 30 days of delivery. Start a return from your order page.",
  "Wrong or damaged items" =>
    "If an item arrives damaged, or isn't what you ordered, send us a photo and we send a replacement.",
  "Missing items" =>
    "If something is missing from your order, tell us which item and we send it within 2 business days.",
  "Resetting your password" =>
    "Use the Forgot password link on the sign-in page. The reset email arrives within a few minutes."
}

articles.each do |title, body|
  Article.find_or_create_by!(title:) do |article|
    article.body = body
  end
end
