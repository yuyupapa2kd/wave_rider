class CaptureJournalChartsJob < ApplicationJob
  queue_as :chart_background

  def perform(snapshot_id)
    snapshot = JournalChartSnapshot.find_by(id: snapshot_id)
    return unless snapshot

    snapshot.with_lock do
      return if snapshot.status == "ready"

      entry = snapshot.journal_entry
      if snapshot.kind == "provisional" && Time.current >= TechnicalAnalysis::Calendar.new.collection_time(snapshot.trade_date)
        snapshot.update!(status: "failed", error_message: "장중 시세를 제때 확보하지 못했습니다. 확정 차트를 별도로 생성합니다.")
        JournalCharts.request!(entry, kind: "final")
        return
      end
      bars = history.fetch(entry.trading_journal.stock.ticker, snapshot.trade_date)
      raise "선택한 날짜의 시세가 없습니다. 거래일과 수집 상태를 확인해 주세요." unless bars.last&.fetch("time") == snapshot.trade_date.iso8601

      data = TechnicalAnalysis::DatasetBuilder.new.build(bars, as_of: snapshot.trade_date)
      snapshot.daily_image.attach(io: StringIO.new(JournalChartRenderer.new(data[:daily], timeframe: "daily").png), filename: "daily-#{snapshot.trade_date}.png", content_type: "image/png")
      if entry.side == "buy" && entry.trading_journal.strategy == "swing"
        snapshot.weekly_image.attach(io: StringIO.new(JournalChartRenderer.new(data[:weekly], timeframe: "weekly").png), filename: "weekly-#{snapshot.trade_date}.png", content_type: "image/png")
      end
      snapshot.update!(source_data: data.slice(:daily, :weekly), status: "ready", captured_at: Time.current, error_message: nil)
    end
  rescue StandardError => error
    snapshot&.update!(status: "failed", error_message: error.message.truncate(250))
    Rails.logger.warn("매매일지 차트 생성 실패 #{snapshot_id}: #{error.class}")
  end

  private

  def history
    TechnicalAnalysis::History.new
  end
end
