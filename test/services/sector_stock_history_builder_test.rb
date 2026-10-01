require "test_helper"

class SectorStockHistoryBuilderTest < ActiveSupport::TestCase
  test "lists collected stocks in every sector they belonged to" do
    old_sector = Sector.create!(name: "미디어")
    current_sector = Sector.create!(name: "게임")
    stock = Stock.create!(ticker: "000100", name: "테스트A")
    uncollected_stock = Stock.create!(ticker: "000101", name: "미수집")

    stock.assign_sector!(sector: old_sector, effective_on: Date.new(2026, 6, 1))
    uncollected_stock.assign_sector!(sector: old_sector, effective_on: Date.new(2026, 6, 1))

    old_snapshot = MarketSnapshot.create!(trade_date: Date.new(2026, 6, 5), snapshot_type: "closing", status: "success")
    old_snapshot.snapshot_items.create!(stock: stock, trade_value: 10_000_000_000, change_rate: 3, volume: 1, current_price: 1_000)

    stock.assign_sector!(sector: current_sector, effective_on: Date.new(2026, 6, 10))
    latest_snapshot = MarketSnapshot.create!(trade_date: Date.new(2026, 6, 10), snapshot_type: "closing", status: "success")
    latest_item = latest_snapshot.snapshot_items.create!(stock: stock, trade_value: 30_000_000_000, change_rate: 7, volume: 1, current_price: 1_300)

    history = SectorStockHistoryBuilder.new

    assert_equal latest_snapshot, history.latest_snapshot
    assert_equal [ latest_item ], history.items_for(old_sector)
    assert_equal [ latest_item ], history.items_for(current_sector)
    assert_not_includes history.items_for(old_sector).map(&:stock), uncollected_stock
  end

  test "includes historical-only sectors after latest-date sectors" do
    historical_sector = Sector.create!(name: "전자")
    latest_sector = Sector.create!(name: "반도체")
    stock = Stock.create!(ticker: "000200", name: "테스트B")

    stock.assign_sector!(sector: historical_sector, effective_on: Date.new(2026, 6, 1))
    MarketSnapshot.create!(trade_date: Date.new(2026, 6, 5), snapshot_type: "closing", status: "success")
                  .snapshot_items
                  .create!(stock: stock, trade_value: 10_000_000_000, change_rate: 1, volume: 1, current_price: 1_000)

    stock.assign_sector!(sector: latest_sector, effective_on: Date.new(2026, 6, 10))
    MarketSnapshot.create!(trade_date: Date.new(2026, 6, 10), snapshot_type: "closing", status: "success")
                  .snapshot_items
                  .create!(stock: stock, trade_value: 20_000_000_000, change_rate: 2, volume: 1, current_price: 1_200)

    summaries = SectorStockHistoryBuilder.new.sector_summaries

    assert_equal [ "반도체", "전자" ], summaries.map { |summary| summary.sector.name }
    assert_equal [ 1, 0 ], summaries.map(&:latest_stock_count)
    assert_equal [ 1, 1 ], summaries.map(&:history_stock_count)
  end
end
