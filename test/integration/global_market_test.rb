require "test_helper"

class GlobalMarketTest < ActionDispatch::IntegrationTest
  test "requires login" do
    get global_market_path
    assert_redirected_to new_session_path
  end

  test "global data renders without a successful domestic snapshot and preserves filters" do
    login
    date = Date.new(2026, 10, 19)
    GlobalAssetSnapshot.create!(trade_date: date, snapshot_type: "closing", asset_code: "bitcoin",
      category: "crypto", category_position: 3, position: 0, name: "비트코인", price: 100,
      change_value: 0, change_rate: 0, source: "test", source_symbol: "BTC-USD", captured_at: Time.current,
      raw_payload: { meta: { exchangeTimezoneName: "UTC", currency: "USD" },
        timestamp: [ Time.utc(2026, 10, 18).to_i ], indicators: { quote: [ { close: [ 100 ] } ] } })

    get global_market_path(trade_date: date, snapshot_type: "closing")

    assert_response :success
    assert_select "title", text: "글로벌 시황 - Wave Rider"
    assert_select ".global-price-canvas", count: 1
    assert_select "select[name='trade_date'] option[selected]", text: date.iso8601
    assert_select "select[name='snapshot_type'] option[selected][value='closing']"
    assert_select "form[action='#{global_market_path}'][method='get']"
    assert_select ".page-heading a" do |links|
      assert_equal market_overview_path(trade_date: date, snapshot_type: "closing"), links.first["href"]
    end
    assert_select ".sector-preview", count: 0
  end

  test "market entry is available without data and does not request global backfill" do
    login
    assert_no_difference -> { SolidQueue::Job.where(class_name: "BackfillGlobalAssetChartsJob").count } do
      get market_overview_path(trade_date: "2020-01-01", snapshot_type: "closing")
    end
    assert_response :success
    assert_select ".global-assets", count: 0
    assert_select ".global-market-entry a[target='_blank']" do |links|
      assert_equal global_market_path(trade_date: "2020-01-01", snapshot_type: "closing"), links.first["href"]
    end
  end

  test "invalid query falls back to valid date and snapshot" do
    login
    get global_market_path(trade_date: "invalid", snapshot_type: "invalid")
    assert_response :success
    assert_select "select[name='snapshot_type'] option[selected][value='intraday']"
  end

  private

  def login
    post session_path, params: { username: "admin", password: "change-me" }
  end
end
