require "test_helper"

class DueSnapshotEnqueuerTest < ActiveSupport::TestCase
  test "plans and schedules capture before the window without browser traffic" do
    travel_to Time.zone.local(2026, 6, 12, 8) do
      assert_difference -> { MarketSnapshot.count }, 4 do
        DueSnapshotEnqueuer.new.enqueue_due!
      end
      snapshot = MarketSnapshot.find_by!(trade_date: Date.current, snapshot_type: "intraday")
      assert_equal "pending", snapshot.status
      assert_equal Time.zone.local(2026, 6, 12, 14, 31), snapshot.capture_deadline
      assert SolidQueue::Job.where(class_name: "CollectMarketSnapshotJob", scheduled_at: snapshot.scheduled_at).exists?
      assert_no_difference -> { SolidQueue::Job.where(class_name: "CollectMarketSnapshotJob").count } do
        DueSnapshotEnqueuer.new.enqueue_due!
      end
    end
  end

  test "missed intraday window does not enqueue replacement prices" do
    travel_to Time.zone.local(2026, 6, 12, 14, 31) do
      DueSnapshotEnqueuer.new.enqueue_due!
      snapshot = MarketSnapshot.find_by!(trade_date: Date.current, snapshot_type: "intraday")
      assert_equal "missed", snapshot.status
      assert_nil snapshot.core_received_at
      assert_not SolidQueue::Job.where(class_name: "CollectMarketSnapshotJob").any? { |j| j.arguments["arguments"] == [ "intraday", Date.current.iso8601 ] }
    end
  end

  test "existing successful legacy records are preserved" do
    date = Date.new(2026, 6, 12)
    snapshot = MarketSnapshot.create!(trade_date: date, snapshot_type: "closing", status: "success")
    stock = Stock.create!(ticker: "005930", name: "삼성전자")
    snapshot.snapshot_items.create!(stock: stock, trade_value: 1, change_rate: 1, volume: 1, current_price: 1)
    travel_to Time.zone.local(2026, 6, 12, 18) do
      DueSnapshotEnqueuer.new.enqueue_due!
    end
    assert_equal 0, snapshot.reload.automation_version
    assert_equal "success", snapshot.status
    assert_equal 1, snapshot.snapshot_items.count
  end

  test "known holidays are skipped" do
    travel_to Time.zone.local(2026, 6, 13, 14, 30) do
      DueSnapshotEnqueuer.new.enqueue_due!
      assert MarketSnapshot.where(trade_date: Date.current).all? { |s| s.status == "skipped" }
    end
  end
end
