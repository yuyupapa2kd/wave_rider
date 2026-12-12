require "test_helper"

class JournalChartsTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    @old_adapter = ActiveJob::Base.queue_adapter
    ActiveJob::Base.queue_adapter = :test
    stock = Stock.create!(ticker: "765432", name: "차트보관검증")
    @journal = TradingJournal.create!(stock: stock, strategy: "swing", review_date: Date.new(2026, 10, 19))
    @entry = @journal.journal_entries.create!(side: "buy", trade_date: @journal.review_date)
  end

  teardown do
    ActiveJob::Base.queue_adapter = @old_adapter
  end

  test "chart captures PNGs and source data once and never overwrites ready version" do
    snapshot = @entry.journal_chart_snapshots.create!(trade_date: @entry.trade_date, kind: "reconstructed")
    bars = (0...70).map do |i|
      price = 100.0 + Math.sin(i / 5.0) * 10
      { "time" => (@entry.trade_date - 69 + i).iso8601, "open" => price, "close" => price + 1, "high" => price + 3, "low" => price - 2, "volume" => 1000.0 + i }
    end
    provider = Object.new
    provider.define_singleton_method(:fetch) { |_ticker, _date| bars }
    capture(snapshot, provider)
    assert_equal "ready", snapshot.reload.status
    assert snapshot.daily_image.attached?
    assert snapshot.weekly_image.attached?
    assert snapshot.daily_image.download.start_with?("\x89PNG".b)
    assert_equal "2026-10-19", snapshot.source_data["daily"].last["time"]
    checksum = snapshot.daily_image.blob.checksum
    previous_source = snapshot.source_data.deep_dup
    provider.define_singleton_method(:fetch) { |_ticker, _date| raise "must not fetch a saved version" }
    capture(snapshot, provider)
    assert_equal "ready", snapshot.reload.status
    assert_equal checksum, snapshot.daily_image.blob.checksum
    assert_equal previous_source, snapshot.source_data
    @entry.update!(trade_date: @entry.trade_date - 1)
    JournalCharts.request!(@entry)
    assert_equal 2, @entry.journal_chart_snapshots.count
    assert_equal previous_source, snapshot.reload.source_data
  end

  test "failed generation keeps journal and makes failure visible" do
    snapshot = @entry.journal_chart_snapshots.create!(trade_date: @entry.trade_date, kind: "reconstructed")
    provider = Object.new
    provider.define_singleton_method(:fetch) { |_ticker, _date| raise "시세 제공 지연" }
    capture(snapshot, provider)
    assert_equal "failed", snapshot.reload.status
    assert_equal "시세 제공 지연", snapshot.error_message
    assert TradingJournal.exists?(@journal.id)
    JournalCharts.request!(@entry, retry_failed: true)
    assert_equal "pending", snapshot.reload.status
    assert_enqueued_jobs 1, only: CaptureJournalChartsJob
  end

  test "provisional version gets a separate final version after close" do
    travel_to Time.zone.local(2026, 10, 20, 12) do
      @entry.update!(trade_date: Date.current)
      first = JournalCharts.request!(@entry)
      assert_equal "provisional", first.kind
      assert_no_difference "JournalChartSnapshot.count" do
        JournalCharts.request!(@entry)
      end
    end
    travel_to Time.zone.local(2026, 10, 20, 17) do
      assert_equal Date.new(2026, 10, 20), TechnicalAnalysis::Calendar.new.latest_due_date
      assert_equal @entry.reload.trade_date, @entry.journal_chart_snapshots.first.trade_date
      RefreshJournalChartsJob.perform_now
    end
    assert_equal %w[final provisional], @entry.journal_chart_snapshots.order(:kind).pluck(:kind)
  end

  private

  def capture(snapshot, provider)
    job = CaptureJournalChartsJob.new
    job.define_singleton_method(:history) { provider }
    job.perform(snapshot.id)
  end
end
