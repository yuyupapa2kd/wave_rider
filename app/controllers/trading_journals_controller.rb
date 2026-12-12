class TradingJournalsController < ApplicationController
  def index
    @month = Date.strptime(params.fetch(:month, Date.current.strftime("%Y-%m")), "%Y-%m").beginning_of_month
    range = @month.beginning_of_week(:sunday)..@month.end_of_month.end_of_week(:sunday)
    @days = range.to_a
    @events = JournalEntry.includes(trading_journal: :stock).where(trade_date: range).where.not(price: nil, quantity: nil).order(:trade_date, :position, :id).group_by(&:trade_date)
    @drafts = TradingJournal.includes(:stock).where(status: "draft", review_date: range).group_by(&:review_date)
  rescue Date::Error
    redirect_to trading_journals_path, alert: "올바른 월을 선택해 주세요."
  end

  def new
    @stocks = Stock.order(:name)
    @date = params[:date].presence || Date.current.iso8601
  end

  def create
    stock = Stock.find_by!(ticker: params[:ticker]) if params[:ticker].present?
    stock ||= Stock.find(params[:stock_id])
    strategy = params[:strategy]
    raise JournalWriter::Invalid, "일지 유형을 선택해 주세요." unless TradingJournal::STRATEGIES.key?(strategy)

    date = Date.iso8601(params[:review_date].presence || Date.current.iso8601)
    stock.with_lock do
      @journal = TradingJournal.find_or_create_by!(stock: stock, strategy: strategy, status: %w[draft holding]) do |record|
        record.status = "draft"
        record.review_date = date
      end
      @entry = @journal.journal_entries.create!(side: "buy", trade_date: date) if @journal.journal_entries.empty?
    end
    JournalCharts.request!(@entry) if @entry
    redirect_to trading_journal_path(@journal)
  rescue ActiveRecord::RecordNotFound, ActiveRecord::RecordInvalid, JournalWriter::Invalid, Date::Error => error
    redirect_to new_trading_journal_path, alert: error.message
  end

  def show
    @journal = TradingJournal.includes(:stock).find(params[:id])
    @entries = @journal.ordered_entries.includes(images_attachments: :blob, journal_chart_snapshots: [ daily_image_attachment: :blob, weekly_image_attachment: :blob ]).to_a
    @accounting = JournalAccounting.new(@entries)
  end

  def update
    journal = TradingJournal.find(params[:id])
    journal.update!(review_date: Date.iso8601(params[:review_date]))
    redirect_to trading_journal_path(journal), notice: "검토 날짜를 저장했습니다."
  rescue ActiveRecord::RecordInvalid, Date::Error => error
    redirect_to trading_journal_path(journal), alert: error.message
  end
end
