require "test_helper"

class JournalAccountingTest < ActiveSupport::TestCase
  test "partial sale then additional purchase uses remaining weighted cost" do
    entries = [ entry("buy", 100, 10, 1), entry("sell", 120, 4, 2), entry("buy", 200, 6, 3), entry("sell", 180, 6, 4) ]
    result = JournalAccounting.new(entries)
    assert_empty result.errors
    assert_equal 6, result.remaining
    assert_equal 150, result.average_price
    assert_equal 260, result.realized_profit
    assert_equal 1300, result.sold_cost
    assert_equal 20, result.return_rate
    assert_equal "holding", result.status
  end

  test "future purchases cannot cover earlier oversells" do
    result = JournalAccounting.new([ entry("buy", 100, 3, 1), entry("sell", 120, 4, 2), entry("buy", 100, 2, 3) ])
    assert result.errors.any?
  end

  test "blank drafts do not affect status or profit and full exit completes" do
    draft = JournalEntry.new(side: "buy", trade_date: Date.current, position: 1)
    result = JournalAccounting.new([ draft ])
    assert_equal "draft", result.status
    assert_nil result.return_rate
    result = JournalAccounting.new([ entry("buy", 100, 10, 1), entry("sell", 90, 10, 2) ])
    assert_equal "completed", result.status
    assert_equal(-100, result.realized_profit)
    assert_equal(-10, result.return_rate)
  end

  private

  def entry(side, price, quantity, position)
    JournalEntry.new(side: side, price: price, quantity: quantity, position: position, trade_date: Date.current)
  end
end
