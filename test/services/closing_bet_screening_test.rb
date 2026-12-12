require "test_helper"

class ClosingBetScreeningTest < ActiveSupport::TestCase
  def bar(day, open, high, low, close)
    { "time" => (Date.new(2026, 1, 1) + day).iso8601, "open" => open.to_f, "high" => high.to_f, "low" => low.to_f, "close" => close.to_f }
  end

  def series
    # 0일차 고점 200 → 하락(최저 150) → 판단일 장대양봉
    bars = [ bar(0, 190, 200, 185, 195) ]
    (1..29).each { |day| bars << bar(day, 160, 165, 150, 160) }
    bars << bar(30, 160, 199, 158, 196)
    bars
  end

  test "metrics use prior high, adjustment and combined trade value ratio" do
    values = series.to_h { |b| [ b["time"], 10.0 ] }
    m = ClosingBet::Screening.metrics(series, values, 60.0)
    assert_equal 200.0, m["prior_high"]
    assert_equal series.first["time"], m["prior_high_date"]
    assert_equal 30, m["days_since_high"]
    assert_equal(-25.0, m["drawdown_pct"])
    assert_equal 22.5, m["change_pct"]
    assert_equal 22.5, m["body_pct"]
    assert_equal 0.98, m["prior_high_ratio"]
    assert_equal 6.0, m["value_ratio"]
    assert_in_delta 0.073, m["upper_wick_ratio"], 0.001
  end

  test "latest bar with the same high is treated as the prior high" do
    bars = [ bar(0, 100, 120, 95, 110), bar(1, 100, 105, 90, 95), bar(2, 100, 120, 99, 110), bar(3, 105, 108, 100, 106), bar(4, 106, 125, 105, 124) ]
    m = ClosingBet::Screening.metrics(bars, {}, nil)
    assert_equal bars[2]["time"], m["prior_high_date"]
    assert_equal 2, m["days_since_high"]
    assert_nil m["value_ratio"]
  end

  test "any single actor with six buying days passes the flow check" do
    today = Date.new(2026, 12, 14)
    rows = (1..10).map do |offset|
      { date: today - offset, foreign: offset <= 6 ? 10 : -50, institution: -1, pension: 0, individual: 5 }
    end
    rows << { date: today, foreign: 999, institution: 999, pension: 999, individual: 0 }
    flows = ClosingBet::Screening.flow_summary(rows, before: today)
    assert_equal 10, flows["days"]
    assert_equal 6, flows.dig("foreign", "buy_days")
    assert_equal(-140, flows.dig("foreign", "sum"))
    metrics = { "body_pct" => 12.0, "change_pct" => 15.0, "prior_high_ratio" => 1.01, "value_ratio" => 6.0,
                "upper_wick_ratio" => 0.2, "days_since_high" => 5, "drawdown_pct" => -3.0, "flows" => flows }
    checks = ClosingBet::Screening.classify(metrics, 0.5)
    assert checks["c1"]
    assert checks["c2"]
    assert_not checks["c3"]
    assert_not checks["c5"]
    assert checks["c6"]
    assert checks["c7"]
    assert_equal 2, ClosingBet::Screening.score(checks)
    assert_equal "정식후보", ClosingBet::Screening.grade(metrics, checks)
  end

  test "gap-up small body becomes watch list, not a formal candidate" do
    metrics = { "body_pct" => 2.4, "change_pct" => 25.6, "prior_high_ratio" => 0.82, "value_ratio" => 31.6,
                "upper_wick_ratio" => 0.12, "days_since_high" => 84, "drawdown_pct" => -51.0, "flows" => nil }
    checks = ClosingBet::Screening.classify(metrics, 2.29)
    assert_not checks["c1"]
    assert_nil checks["c6"]
    assert_equal "관찰군", ClosingBet::Screening.grade(metrics, checks)
  end

  test "limit up price follows KRX tick sizes" do
    assert_equal 22_100, ClosingBet::Screening.limit_up_price(17_030)
    assert_equal 12_580, ClosingBet::Screening.limit_up_price(9_680)
    assert_equal 1_671, ClosingBet::Screening.limit_up_price(1_286)
    assert_equal 16_840, ClosingBet::Screening.limit_up_price(12_960)
  end

  test "excluded instruments are not screenable" do
    ok = { "marketCode" => "10", "auditInfo" => "정상", "state" => "증거금100%", "upSizeName" => "소형주", "name" => "이글루" }
    assert ClosingBet::Screening.screenable?(ok)
    assert ClosingBet::Screening.screenable?(ok.merge("orderWarning" => "2", "state" => "투자주의"))
    [ { "marketCode" => "8" }, { "auditInfo" => "관리종목" }, { "state" => "거래정지" }, { "upSizeName" => "" }, { "name" => "삼성전자우" }, { "name" => "기업스팩1호" } ].each do |attributes|
      assert_not ClosingBet::Screening.screenable?(ok.merge(attributes))
    end
  end
end
