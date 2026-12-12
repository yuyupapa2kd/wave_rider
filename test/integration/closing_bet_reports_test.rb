require "test_helper"

class ClosingBetReportsTest < ActionDispatch::IntegrationTest
  # 병렬 테스트끼리 저장 폴더가 겹치지 않도록 테스트마다 다른 날짜를 쓴다.
  setup do
    @date = (Date.new(2099, 1, 1) + SecureRandom.random_number(30_000)).iso8601
    @dir = ClosingBet::Screening::ROOT.join("preview-#{@date}")
    FileUtils.mkdir_p(@dir)
    chart = (0...30).map { |i| [ (Date.iso8601(@date) - 30 + i).iso8601, 100.0, 105.0, 95.0, 101.0, 10.0 ] }
    flows = { "days" => 10, "foreign" => { "buy_days" => 7, "sum" => 120 }, "institution" => { "buy_days" => 2, "sum" => -40 },
              "pension" => { "buy_days" => 0, "sum" => 0 }, "rows" => [ { "date" => "2099-01-02", "foreign" => 30, "institution" => -10, "pension" => 0, "individual" => -20 } ] }
    stock = { "ticker" => "067920", "name" => "이글루", "market" => "코스닥", "rank" => 62, "trade_value_eok" => 923.0, "grade" => "정식후보", "score" => 3,
              "sector" => "보안", "index_change_pct" => 2.29, "warning" => nil,
              "metrics" => { "change_pct" => 22.62, "body_pct" => 22.62, "prior_high" => 9680.0, "prior_high_date" => chart[-2][0], "prior_high_ratio" => 1.2262,
                             "today_value_eok" => 923.0, "value_avg_eok" => 53.6, "value_ratio" => 17.2, "upper_wick_ratio" => 0.0, "upper_wick_pct" => 0.0,
                             "days_since_high" => 1, "drawdown_pct" => 0.0, "flows" => flows, "limit_up" => false, "ma20_disparity" => 140.1 },
              "checks" => { "c1" => true, "c2" => true, "c3" => true, "c5" => false, "c6" => true, "c7" => true }, "chart" => chart }
    packet = { "status" => "ready", "decision_time" => "#{@date}T15:00:05+09:00", "data_date" => @date, "checklist_version" => "cb-checklist-v1",
               "counts" => { "formal" => 1, "watch" => 0 }, "indices" => [ { "market_code" => "10", "name" => "코스닥", "change_pct" => 2.29 } ],
               "universe" => [ stock ], "candidates" => [ "067920" ] }
    @dir.join("screening.json").write(JSON.generate(packet))
    post session_path, params: { username: "admin", password: "change-me" }
  end

  teardown { FileUtils.rm_rf(@dir) }

  test "renders fixed candidate cards from the screening packet" do
    get closing_bet_report_path(date: @date, preview: 1)
    assert_response :success
    assert_select "article[data-cb-card='067920']", 1
    assert_select ".cb-grade", text: /정식후보 · 보조 3\/4/
    assert_select ".cb-chart svg", 1
    assert_includes response.body, "120일 고점"
    assert_includes response.body, "외인 7/10일"
    assert_includes response.body, "-10"
  end

  test "shows an empty state when no packet exists" do
    get closing_bet_report_path(date: (Date.iso8601(@date) + 1).iso8601)
    assert_response :success
    assert_includes response.body, "판정 자료가 없습니다"
  end
end
