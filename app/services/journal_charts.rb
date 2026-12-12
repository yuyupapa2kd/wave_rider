class JournalCharts
  def self.request!(entry, retry_failed: false, kind: nil)
    return if entry.trade_date > Date.current

    if kind.nil? && entry.trade_date < Date.current
      existing = entry.journal_chart_snapshots.where(trade_date: entry.trade_date, kind: %w[final reconstructed], status: "ready").first
      return existing if existing
    end

    kind ||= if entry.trade_date < Date.current
      "reconstructed"
    elsif Time.current < TechnicalAnalysis::Calendar.new.collection_time(entry.trade_date)
      "provisional"
    else
      "final"
    end
    snapshot = entry.journal_chart_snapshots.create_or_find_by!(trade_date: entry.trade_date, kind: kind)
    return if snapshot.status == "ready" || (!snapshot.previously_new_record? && !retry_failed)

    snapshot.update!(status: "pending", error_message: nil)
    begin
      job = CaptureJournalChartsJob.perform_later(snapshot.id)
      raise "차트 작업을 예약하지 못했습니다." unless job
    rescue StandardError
      snapshot.update!(status: "failed", error_message: "차트 작업 예약에 실패했습니다. 재시도해 주세요.")
    end
    snapshot
  end
end
