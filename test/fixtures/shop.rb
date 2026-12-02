# frozen_string_literal: true

# Small program used by the recorder tests. Line numbers matter: tests
# refer to them, so add new code at the bottom.
class Shop
  def initialize(prices)
    @prices = prices
  end

  def total(items)
    sum = 0
    items.each do |item|
      sum += price(item)
    end
    sum
  end

  def price(item)
    @prices.fetch(item)
  end

  def self.open(prices)
    new(prices)
  end
end

class Shop
  def safe_total(items)
    total(items)
  rescue KeyError
    -1
  end
end

class Shop
  def rescued_price(item) = (price(item) rescue 0) # rubocop:disable Style/RescueModifier
end
