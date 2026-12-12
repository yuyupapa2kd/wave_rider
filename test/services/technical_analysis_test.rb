require "test_helper"

class TechnicalAnalysisTest < ActiveSupport::TestCase
  test "EMA uses SMA seed and restarts after unavailable values" do
    values = TechnicalAnalysis::Indicators.exponential([ 1.0, 2.0, 3.0, 4.0, nil, 7.0, 8.0, 9.0 ], 3)
    assert_equal [ nil, nil, 2.0, 3.0, nil, nil, nil, 8.0 ], values
  end

  test "constant prices have zero oscillator and no invented stochastic crossover" do
    bars = Array.new(80) { |i| candle(Date.new(2026, 1, 1) + i, 100.0) }
    data = TechnicalAnalysis::Indicators.calculate(bars, stochastic: true)
    assert_nil data[18]["sma20"]
    assert_equal 100.0, data[19]["sma20"]
    assert_nil data[32]["oscillator"]
    assert_in_delta 0, data[33]["oscillator"]
    assert_nil data.last["slow_k"]
    assert_nil data.last["slow_d"]
  end

  test "weekly OHLC aggregates holidays and excludes current week from slope" do
    calendar = TechnicalAnalysis::Calendar.new
    dates = (Date.new(2026, 1, 5)..Date.new(2026, 6, 3)).select { |date| calendar.session?(date) }
    bars = dates.each_with_index.map { |date, i| candle(date, 100.0 + i, volume: 10) }
    result = TechnicalAnalysis::DatasetBuilder.new(calendar: calendar).build(bars, as_of: dates.last)
    week = result[:weekly].first
    assert_equal bars.first["open"], week["open"]
    assert_equal bars[4]["close"], week["close"]
    assert_equal 50, week["volume"]
    assert_equal false, result[:weekly].last["confirmed"]
    assert_equal "2026-05-29", result[:metrics]["weekly_date"]
    assert_in_delta 1, result[:metrics]["volume_ratio"]
    prior = result[:weekly][-3]["sma20"]
    current = result[:weekly][-2]["sma20"]
    assert_in_delta (current / prior - 1) * 100, result[:metrics]["weekly_slope"]
  end

  test "Friday holiday confirms the week on Thursday and extraordinary close delays collection" do
    calendar = TechnicalAnalysis::Calendar.new
    assert calendar.confirmed_week?(Date.new(2026, 10, 5), Date.new(2026, 10, 8))
    assert_not calendar.confirmed_week?(Date.new(2026, 10, 5), Date.new(2026, 10, 7))
    assert_equal Time.zone.local(2026, 11, 19, 17, 0), calendar.collection_time(Date.new(2026, 11, 19))
    assert_equal Date.new(2026, 10, 8), calendar.latest_due_date(Time.zone.local(2026, 10, 12, 15, 59))
    assert_equal Date.new(2026, 10, 12), calendar.latest_due_date(Time.zone.local(2026, 10, 12, 16, 0))
    assert_not calendar.confirmed_week?(Date.new(2027, 1, 4), Date.new(2027, 1, 8))
  end

  test "volume comparison excludes current volume and requires ten prior sessions" do
    bars = Array.new(11) { |i| candle(Date.new(2026, 10, 1) + i, 100.0, volume: i == 10 ? 100 : 10) }
    builder = TechnicalAnalysis::DatasetBuilder.new
    assert_in_delta 10, builder.build(bars, as_of: Date.new(2026, 10, 11))[:metrics]["volume_ratio"]
    assert_nil builder.build(bars.first(10), as_of: Date.new(2026, 10, 10))[:metrics]["volume_ratio"]
  end

  private

  def candle(date, close, volume: 10)
    { "time" => date.iso8601, "open" => close, "high" => close, "low" => close, "close" => close, "volume" => volume }
  end
end
