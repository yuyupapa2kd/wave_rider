class RefreshJournalChartsJob < ApplicationJob
  queue_as :chart_background

  def perform
    due = TechnicalAnalysis::Calendar.new.latest_due_date
    JournalChartSnapshot.where(kind: "provisional").where("trade_date <= ?", due).includes(:journal_entry).find_each do |snapshot|
      entry = snapshot.journal_entry
      next unless entry.trade_date == snapshot.trade_date

      existing = entry.journal_chart_snapshots.find_by(trade_date: entry.trade_date, kind: "final")
      next if existing&.status.in?(%w[pending ready])

      JournalCharts.request!(entry, retry_failed: true, kind: "final")
    end
  end
end
