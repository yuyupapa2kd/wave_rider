class JournalAccounting
  attr_reader :remaining, :cost, :realized_profit, :sold_cost, :errors

  def initialize(entries)
    @remaining = 0
    @cost = @realized_profit = @sold_cost = 0.to_d
    @errors = []
    @bought = false
    entries.reject(&:marked_for_destruction?).sort_by { |entry| [ entry.trade_date || Date.new(1), entry.position, entry.id || 0 ] }.each do |entry|
      next unless entry.executed?

      price = entry.price.to_d
      quantity = entry.quantity
      if entry.side == "buy"
        @bought = true
        @cost += price * quantity
        @remaining += quantity
      elsif quantity > @remaining
        @errors << "#{entry.trade_date}: 매도 수량이 당시 잔량 #{@remaining}주를 초과합니다."
      else
        allocation = average_price * quantity
        @sold_cost += allocation
        @realized_profit += price * quantity - allocation
        @cost -= allocation
        @remaining -= quantity
      end
    end
  end

  def average_price
    remaining.positive? ? cost / remaining : 0.to_d
  end

  def return_rate
    realized_profit / sold_cost * 100 if sold_cost.positive?
  end

  def status
    @bought ? (remaining.positive? ? "holding" : "completed") : "draft"
  end
end
