class CollectTechnicalChartsJob < ApplicationJob
  queue_as :chart_background

  def perform(trade_date = nil, force = false)
    calendar = TechnicalAnalysis::Calendar.new
    date = trade_date ? Date.iso8601(trade_date.to_s) : calendar.latest_due_date
    return if date > calendar.latest_due_date

    TechnicalAnalysis::Collector.new(calendar: calendar).collect!(date: date, force: force)
  end
end
