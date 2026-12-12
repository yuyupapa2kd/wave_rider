require "test_helper"

class ClosingBetOutcomeTrackerTest < ActiveSupport::TestCase
  def minute(start, open, high, low, close)
    { "start" => start, "open" => open.to_f, "high" => high.to_f, "low" => low.to_f, "close" => close.to_f }
  end

  test "intraday prices are taken at bar ends and patterns follow the gap bucket" do
    bars = [ minute("09:00", 108, 109, 104, 105), minute("09:04", 105, 106, 103, 104), minute("09:29", 103, 103, 100, 101), minute("10:30", 101, 112, 100, 111) ]
    result = ClosingBet::OutcomeTracker.intraday(bars, 100)
    assert_equal({ "09:05" => 4.0, "09:15" => 4.0, "09:30" => 1.0, "10:00" => 1.0 }, result["times"])
    assert_equal "음봉", result["first5m"]
    assert_equal "10:30", result["high_time"]
    assert_equal 9.0, result["early_high_pct"]
    assert_equal "A 갭상승→밀림", ClosingBet::OutcomeTracker.pattern_d1(8.0, result)
  end

  test "flat and gap-down openings are classified by the morning high" do
    flat = { "early_high_pct" => 14.7, "p0930_vs_open" => 2.0 }
    assert_equal "C 보합출발→상승", ClosingBet::OutcomeTracker.pattern_d1(-0.4, flat)
    assert_equal "D 보합출발→약세", ClosingBet::OutcomeTracker.pattern_d1(0.0, flat.merge("early_high_pct" => 1.0))
    assert_equal "E 갭하락→회복", ClosingBet::OutcomeTracker.pattern_d1(-3.0, flat.merge("early_high_pct" => 0.5))
    assert_equal "F 갭하락→지속", ClosingBet::OutcomeTracker.pattern_d1(-3.04, flat.merge("early_high_pct" => -3.04))
    assert_equal "B 갭상승→추가상승", ClosingBet::OutcomeTracker.pattern_d1(2.5, flat)
  end

  test "three day path labels" do
    assert_equal "상승 유지", ClosingBet::OutcomeTracker.pattern_3d(5.33, 4.13)
    assert_equal "반등", ClosingBet::OutcomeTracker.pattern_3d(-1.82, 12.59)
    assert_equal "되돌림", ClosingBet::OutcomeTracker.pattern_3d(2.0, -1.0)
    assert_equal "하락 지속", ClosingBet::OutcomeTracker.pattern_3d(-7.3, -8.99)
    assert_nil ClosingBet::OutcomeTracker.pattern_3d(1.0, nil)
  end
end
