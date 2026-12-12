require "test_helper"

class CollectionStatusTest < ActionDispatch::IntegrationTest
  setup do
    post session_path, params: { username: "admin", password: "change-me" }
  end

  test "core data is visible while indicators are pending without recollection controls" do
    date = Date.new(2026, 10, 22)
    snapshot = CollectionAutomation::Schedule.plan!(date, "intraday")
    snapshot.update!(status: "enriching", core_received_at: Time.zone.local(2026, 10, 22, 14, 30, 10))
    stock = Stock.create!(ticker: "005930", name: "삼성전자")
    snapshot.snapshot_items.create!(stock: stock, current_price: 1000, trade_value: 100_000_000_000, volume: 100, change_rate: 1)
    get market_overview_path(trade_date: date, snapshot_type: "intraday")
    assert_response :success
    assert_select ".collection-status", text: /핵심 확보 · 지표 보완 중/
    assert_select ".stock-card", count: 1
    assert_includes response.body, "지표 자동 보완 대기"
    assert_select "button", text: "재수집", count: 0
    assert_select ".toolbar form[action='#{collection_path}']", count: 0
  end

  test "preplanned next session does not become default market date" do
    current = Date.current
    MarketSnapshot.create!(trade_date: current, snapshot_type: "closing", status: "success")
    CollectionAutomation::Schedule.plan!(current + 1, "intraday")
    get market_overview_path
    assert_response :success
    assert_select "select[name='trade_date'] option[selected]", text: current.iso8601
  end
end
