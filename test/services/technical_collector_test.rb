require "test_helper"

class TechnicalCollectorTest < ActiveSupport::TestCase
  class Client
    attr_reader :last_response_headers
    attr_accessor :fail_ticker

    def initialize
      @last_response_headers = { "cont-yn" => "N" }
    end

    def post(_endpoint, _api_id, body, **_headers)
      raise "시세 제공 실패" if body[:stk_cd] == fail_ticker

      { "result_list" => [ { "dt" => "20261020", "open_pric" => "100", "high_pric" => "120", "low_pric" => "90", "cur_prc" => "110", "trde_qty" => "1000" } ] }
    end
  end

  test "failed stock retains previous good data and retry only fills missing or failed stocks" do
    travel_to Time.zone.local(2026, 10, 20, 17) do
      date = Date.current
      stock = Stock.create!(ticker: "123456", name: "수집검증")
      snapshot = MarketSnapshot.create!(trade_date: date, snapshot_type: "closing", status: "success")
      snapshot.snapshot_items.create!(stock: stock)
      dataset = TechnicalChartDataset.create!(stock: stock, trade_date: date - 1, daily: [ { time: "2026-10-19", close: 99 } ])
      client = Client.new
      client.fail_ticker = stock.ticker
      collector = TechnicalAnalysis::Collector.new(client: client)
      run = collector.collect!(date: date)
      assert_equal "partial", run.status
      assert_equal 1, run.failure_count
      assert_equal 99, dataset.reload.daily.last["close"]
      assert_equal date - 1, dataset.trade_date
      client.fail_ticker = nil
      run = collector.collect!(date: date)
      assert_equal "success", run.status
      assert_equal date, dataset.reload.trade_date
      assert_nil dataset.error_message

      added = Stock.create!(ticker: "0017J0", name: "추가편입검증")
      snapshot.snapshot_items.create!(stock: added)
      run = collector.collect!(date: date)
      assert_equal 2, run.total_count
      assert_equal "success", run.status
      assert_equal date, TechnicalChartDataset.find_by!(stock: added).trade_date
    end
  end
end
