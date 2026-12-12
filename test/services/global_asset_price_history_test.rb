require "test_helper"

class GlobalAssetPriceHistoryTest < ActiveSupport::TestCase
  test "20 calendar days excludes future daily closes and keeps one observed point per date" do
    snapshot = GlobalAssetSnapshot.new(trade_date: "2026-10-20", snapshot_type: "intraday", source_symbol: "^KS11", raw_payload: {
      meta: { exchangeTimezoneName: "Asia/Seoul", regularMarketTime: Time.zone.parse("2026-10-20 16:00").to_i, regularMarketPrice: 999 },
      timestamp: [ "2026-09-30 09:00", "2026-10-01 09:00", "2026-10-19 09:00", "2026-10-20 09:00" ].map { |at| Time.zone.parse(at).to_i },
      indicators: { quote: [ { close: [ 1, 2, 3, 999 ] } ] },
      observations: [
        { timestamp: Time.zone.parse("2026-10-20 14:25").to_i, price: 4 },
        { timestamp: Time.zone.parse("2026-10-20 14:30").to_i, price: 5 },
        { timestamp: Time.zone.parse("2026-10-20 14:35").to_i, price: 999 }
      ]
    })
    points = GlobalAssets::PriceHistory.new(snapshot).call[:points]
    assert_equal %w[2026-10-01 2026-10-19 2026-10-20], points.pluck(:time)
    assert_equal [ 2, 3, 5 ], points.pluck(:value)
    assert points.last[:pending]
    snapshot.snapshot_type = "closing"
    points = GlobalAssets::PriceHistory.new(snapshot).call[:points]
    assert_equal 999, points.last[:value]
    assert_not points.last[:pending]
  end

  test "US local dates and daylight savings respect Korean cutoff" do
    snapshot = GlobalAssetSnapshot.new(trade_date: "2026-10-20", snapshot_type: "intraday", source_symbol: "^IXIC", raw_payload: {
      meta: { exchangeTimezoneName: "America/New_York" },
      timestamp: [ Time.utc(2026, 10, 19, 13, 30).to_i, Time.utc(2026, 10, 20, 13, 30).to_i ],
      indicators: { quote: [ { close: [ 100, 999 ] } ] }
    })
    points = GlobalAssets::PriceHistory.new(snapshot).call[:points]
    assert_equal [ "2026-10-19" ], points.pluck(:time)
    assert_equal "2026-10-19T16:00:00-04:00", points.first[:observed_at]
  end

  test "crypto unfinished daily candle is excluded without verified observation" do
    snapshot = GlobalAssetSnapshot.new(trade_date: "2026-10-20", snapshot_type: "intraday", source_symbol: "BTC-USD", raw_payload: {
      meta: { exchangeTimezoneName: "UTC" },
      timestamp: [ Time.utc(2026, 10, 19).to_i, Time.utc(2026, 10, 20).to_i ],
      indicators: { quote: [ { close: [ 100, 999 ] } ] }
    })
    history = GlobalAssets::PriceHistory.new(snapshot).call
    assert_equal [ 100 ], history[:points].pluck(:value)
    assert history[:incomplete]
  end

  test "unknown source timezone does not turn current price into historical data" do
    snapshot = GlobalAssetSnapshot.new(raw_payload: { meta: { regularMarketPrice: 100 } })
    assert_empty GlobalAssets::PriceHistory.new(snapshot).call[:points]
  end
end
