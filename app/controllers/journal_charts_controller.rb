class JournalChartsController < ApplicationController
  def show
    entry = JournalEntry.includes(journal_chart_snapshots: [ daily_image_attachment: :blob, weekly_image_attachment: :blob ]).find(params[:entry_id])
    render partial: "trading_journals/charts", locals: { entry: entry }
  end

  def create
    entry = JournalEntry.find(params[:entry_id])
    JournalCharts.request!(entry, retry_failed: true)
    redirect_to trading_journal_path(entry.trading_journal), notice: "차트 생성을 요청했습니다. 잠시 후 새로고침해 주세요."
  end
end
