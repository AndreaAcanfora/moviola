# frozen_string_literal: true

# A small checkout with a bug, used for the demo recording:
#
#   moviola run examples/checkout.rb
#
# Somewhere a country code goes wrong and the tax lookup fails. Open the
# recording, which starts at the exception, and step back to find where.

TAX_RATES = { "IT" => 0.22, "DE" => 0.19, "GB" => 0.20 }.freeze

Item = Struct.new(:name, :price, :quantity)

class Cart
  def initialize(country)
    @country = country
    @items = []
  end

  def add(name, price, quantity = 1)
    @items << Item.new(name, price, quantity)
    self
  end

  def subtotal
    @items.sum { |item| item.price * item.quantity }
  end

  def total
    taxed = subtotal * (1 + tax_rate)
    taxed.round(2)
  end

  private

  def tax_rate
    code = normalize(@country)
    TAX_RATES.fetch(code)
  end

  def normalize(country)
    code = country.strip.upcase
    code = "UK" if code == "UNITED KINGDOM"
    code
  end
end

orders = [
  ["it", [["espresso", 1.20, 2], ["cornetto", 1.50, 1]]],
  [" de ", [["pretzel", 2.10, 3]]],
  ["United Kingdom", [["scone", 2.50, 2], ["tea", 3.00, 1]]]
]

orders.each do |country, lines|
  cart = Cart.new(country)
  lines.each { |name, price, quantity| cart.add(name, price, quantity) }
  puts format("%-16s %8.2f", country.strip, cart.total)
end
