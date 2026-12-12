require "test_helper"

class WeeklySectorStocksTest < ActionDispatch::IntegrationTest
  setup do
    @date = Date.new(2026, 10, 20)
    @sector = Sector.create!(name: "주봉테스트섹터")
    @snapshot = MarketSnapshot.create!(trade_date: @date, snapshot_type: "closing", status: "success")
    @stocks = 3.times.map do |i|
      stock = Stock.create!(ticker: "00#{1000 + i}", name: "주봉#{i}")
      stock.assign_sector!(sector: @sector, effective_on: @date)
      @snapshot.snapshot_items.create!(stock: stock, trade_value: 300 - i, change_rate: 1, volume: 1, current_price: 100)
      stock
    end
  end

  test "chart data and collection require authentication" do
    get technical_stock_chart_path(@stocks.first)
    assert_redirected_to new_session_path
    post weekly_chart_collection_path
    assert_redirected_to new_session_path
  end

  test "new sector screen keeps every stock and daily charts initially collapsed" do
    login
    get weekly_sector_stocks_path
    assert_response :success
    assert_select "a[href='#{weekly_sector_stock_path(@sector)}']"
    get weekly_sector_stock_path(@sector)
    assert_response :success
    assert_select ".weekly-stock-card", count: 3
    assert_select "details.technical-daily-details:not([open])", count: 3
    assert_select "img.stock-chart", count: 0
    get sector_stock_path(@sector)
    assert_select "img.stock-chart", count: 3
  end

  test "distance sorting uses absolute distance and puts stale data last" do
    login
    @stocks.each_with_index do |stock, i|
      TechnicalChartDataset.create!(stock: stock, trade_date: i == 2 ? @date - 1 : @date, metrics: { daily_distance: [ -2, 1, 0.1 ][i] })
    end
    travel_to Time.zone.local(2026, 10, 20, 17) do
      get weekly_sector_stock_path(@sector, sort: "distance")
      assert_response :success
      assert_equal [ "주봉1", "주봉0", "주봉2" ], css_select(".weekly-stock-card h2").map(&:text)
    end
  end

  test "chart endpoint returns only requested timeframe and does not leak errors" do
    login
    get technical_stock_chart_path(@stocks.first)
    assert_response :not_found
    dataset = TechnicalChartDataset.create!(stock: @stocks.first, trade_date: @date,
      daily: [ { time: "2026-10-20", close: 100 } ], weekly: [ { time: "2026-10-19", close: 100, confirmed: false } ])
    get technical_stock_chart_path(@stocks.first, timeframe: "weekly")
    assert_response :success
    assert_equal dataset.weekly, response.parsed_body["bars"]
    get technical_stock_chart_path(@stocks.first, timeframe: "daily")
    assert_equal dataset.daily, response.parsed_body["bars"]
    orphan = Stock.create!(ticker: "999999", name: "미편입")
    get technical_stock_chart_path(orphan)
    assert_response :not_found
  end

  private

  def login
    post session_path, params: { username: "admin", password: "change-me" }
  end
end
