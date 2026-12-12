require "test_helper"

class CollectionAutomationTest < ActiveSupport::TestCase
  class Source
    attr_accessor :fail_metrics, :after_rank, :source_time
    attr_reader :rank_calls
    def initialize
      @rank_calls = 0
    end
    def trading_day?(_date) = true
    def last_response_headers = { "date" => (@source_time || Time.current).httpdate }
    def top_volume_candidates
      @rank_calls += 1
      @after_rank&.call
      [ { ticker: "005930", name: "삼성전자", trade_value: 200_000_000_000, volume: 100, current_price: 1000,
          change_rate: BigDecimal("11"), raw_payload: { "source_price" => 1000 } } ]
    end
    def investor_flows(_ticker, date)
      raise Kiwoom::ApiError.new("temporary", endpoint: "/test") if @fail_metrics
      11.times.map { |i| { date: date - i, institution: 1, pension: 2, foreign: 3, individual: -6, raw_payload: {} } }
    end
    def daily_execution_strength(_ticker)
      11.times.map { |i| { date: Date.new(2026, 10, 22) - i, execution_strength: 100, raw_payload: {} } }
    end
  end

  setup do
    @date = Date.new(2026, 10, 22)
    @source = Source.new
    @collector = MarketSnapshotCollector.new(client: @source)
  end

  test "late responses cannot publish core values" do
    travel_to Time.zone.local(2026, 10, 22, 14, 30, 59) do
      @source.after_rank = -> { travel 1.second }
      assert_raises(MarketSnapshotCollector::CollectionError) { capture }
      snapshot = MarketSnapshot.find_by!(trade_date: @date, snapshot_type: "intraday")
      assert_equal "missed", snapshot.status
      assert_nil snapshot.core_received_at
      assert_empty snapshot.snapshot_items
    end
  end

  test "source timestamp outside the permitted window cannot be published" do
    travel_to Time.zone.local(2026, 10, 22, 14, 30, 5) do
      @source.source_time = Time.zone.local(2026, 10, 22, 14, 29)
      assert_raises(MarketSnapshotCollector::CollectionError) { capture }
      assert_nil MarketSnapshot.find_by!(trade_date: @date, snapshot_type: "intraday").core_received_at
    end
  end

  test "early capture and stale next-day job cannot fetch current rankings" do
    travel_to Time.zone.local(2026, 10, 22, 14, 29, 59) do
      capture
      assert_equal 0, @source.rank_calls
    end
    travel_to Time.zone.local(2026, 10, 23, 8) do
      snapshot = capture
      assert_equal "missed", snapshot.status
      assert_equal @date, snapshot.trade_date
      assert_equal 0, @source.rank_calls
    end
  end

  test "core is retained when indicators fail and retries preserve selections" do
    travel_to Time.zone.local(2026, 10, 22, 14, 30, 5) do
      @source.fail_metrics = true
      snapshot = capture
      @collector.enrich!(snapshot)
      item = snapshot.snapshot_items.sole
      assert_equal "enriching", snapshot.reload.status
      assert_equal "pending", item.reload.metrics_state
      sector = Sector.create!(name: "반도체 테스트")
      LeaderSelection.select!(market_snapshot: snapshot, sector: sector, stock: item.stock)
      core_time = snapshot.core_received_at
      travel 5.minutes
      @source.fail_metrics = false
      @collector.enrich!(snapshot)
      assert_equal "success", snapshot.reload.status
      assert_equal 10, item.daily_metrics.count
      assert item.daily_metrics.all? { |metric| metric.metric_date < @date }
      assert_equal item.id, snapshot.snapshot_items.sole.id
      assert_equal 1, snapshot.leader_selections.count
      assert_equal core_time, snapshot.core_received_at
      capture
      assert_equal 1, @source.rank_calls
    end
  end

  test "expired lease cannot commit after a replacement worker takes ownership" do
    travel_to Time.zone.local(2026, 10, 22, 14, 30) do
      snapshot = CollectionAutomation::Schedule.plan!(@date, "intraday")
      original = CollectionAutomation::Lease.new(snapshot)
      assert original.acquire
      travel 91.seconds
      replacement = CollectionAutomation::Lease.new(MarketSnapshot.find(snapshot.id))
      assert replacement.acquire
      assert_raises(CollectionAutomation::Lease::Lost) { original.commit { snapshot.update!(core_payload: [ "invalid" ]) } }
      replacement.commit { snapshot.reload.update!(failure_message: "recovered") }
      assert_empty snapshot.reload.core_payload
    end
  end

  test "expired enrichment becomes partial without deleting stored core" do
    travel_to Time.zone.local(2026, 10, 22, 14, 30) do
      snapshot = capture
      travel_to snapshot.enrichment_deadline
      CollectionAutomation::Supervisor.new.tick
      assert_equal "partial", snapshot.reload.status
      assert_equal 1, snapshot.snapshot_items.count
    end
  end

  test "queued jobs keep their original date after midnight" do
    travel_to Time.zone.local(2026, 10, 23, 8) do
      job = CollectMarketSnapshotJob.new
      job.enqueued_at = Time.zone.local(2026, 10, 22, 14, 30)
      job.perform("intraday")
      assert_equal "missed", MarketSnapshot.find_by!(trade_date: @date, snapshot_type: "intraday").status
      assert_not MarketSnapshot.exists?(trade_date: Date.current)
    end
  end

  private

  def capture
    @collector.collect!(trade_date: @date, snapshot_type: "intraday", core_only: true)
  end
end
