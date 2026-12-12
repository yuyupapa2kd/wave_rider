require "test_helper"

class NavigationTest < ActionDispatch::IntegrationTest
  setup do
    post session_path, params: { username: "admin", password: "change-me" }
  end

  test "entry dashboard has four destination cards and no market collection" do
    assert_no_difference "MarketSnapshot.count" do
      get root_path
    end
    assert_response :success
    assert_select "title", text: "대시보드 - Wave Rider"
    assert_select "main a", count: 4
    assert_select ".dashboard-entry[href='#{trading_journals_path}']", text: "매매일지"
    assert_select ".dashboard-entry[href='#{market_overview_path}']", text: "오늘의 시황"
    assert_select ".dashboard-entry[href='#{sector_stocks_path}']", text: "섹터 목록 - 일봉"
    assert_select ".dashboard-entry[href='#{weekly_sector_stocks_path}']", text: "섹터 목록 - 주봉"
    assert_select "main form", count: 0
  end

  test "legacy root query links preserve market selection" do
    get root_path(trade_date: "2026-10-19", snapshot_type: "closing")
    assert_redirected_to market_overview_path(trade_date: "2026-10-19", snapshot_type: "closing")
  end

  test "renamed pages return to entry dashboard" do
    [ [ market_overview_path, "오늘의 시황" ], [ sector_stocks_path, "섹터 목록 - 일봉" ], [ weekly_sector_stocks_path, "섹터 목록 - 주봉" ] ].each do |path, name|
      get path
      assert_response :success
      assert_select "h1", text: name
      assert_select "a.brand[href='#{root_path}']", text: "Wave Rider"
      assert_select "main a[href='#{root_path}']", text: "대시보드"
    end
    get market_overview_path
    assert_select "form[action='#{market_overview_path}'][method='get']"
  end

  test "invalid collection date returns to market page" do
    post collection_path, params: { trade_date: "invalid", snapshot_type: "closing" }
    assert_redirected_to market_overview_path
  end
end
