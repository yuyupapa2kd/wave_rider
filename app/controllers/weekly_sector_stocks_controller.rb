class WeeklySectorStocksController < ApplicationController
  SORTS = {
    "default" => "기존 순서", "distance" => "20일선에 가까운 순",
    "volume" => "거래량 배수 높은 순", "slope" => "20주선 상승률 높은 순"
  }.freeze

  def index
    load_history
    @sector_summaries = @history.sector_summaries
  end

  def show
    load_history
    @sector = Sector.find(params[:sector_id])
    @items = @history.items_for(@sector)
    @datasets = TechnicalChartDataset.summaries.where(stock_id: @items.map(&:stock_id)).index_by(&:stock_id)
    @sort = SORTS.key?(params[:sort]) ? params[:sort] : "default"
    sort_items unless @sort == "default"
  end

  def chart
    stock = Stock.joins(snapshot_items: :market_snapshot).merge(MarketSnapshot.where(status: "success")).find(params[:stock_id])
    dataset = TechnicalChartDataset.find_by(stock: stock)
    return render json: { error: "시세 수집 대기 중입니다" }, status: :not_found unless dataset&.trade_date

    timeframe = params[:timeframe] == "daily" ? "daily" : "weekly"
    render json: {
      bars: dataset.public_send(timeframe), trade_date: dataset.trade_date,
      captured_at: dataset.captured_at, error: dataset.error_message.present? ? "갱신 실패" : nil,
      timeframe: timeframe, market: "KRX 정규장 · 수정주가"
    }
  end

  def collect
    CollectTechnicalChartsJob.perform_later(nil, true)
    redirect_back fallback_location: weekly_sector_stocks_path, notice: "주봉·일봉 시세 수집을 예약했습니다."
  end

  private

  def load_history
    @history = SectorStockHistoryBuilder.new
    @latest_snapshot = @history.latest_snapshot
    @run = TechnicalChartRun.order(trade_date: :desc).first
    @expected_date = TechnicalAnalysis::Calendar.new.latest_due_date
  end

  def sort_items
    metric = { "distance" => "daily_distance", "volume" => "volume_ratio", "slope" => "weekly_slope" }.fetch(@sort)
    @items = @items.each_with_index.sort_by do |item, index|
      dataset = @datasets[item.stock_id]
      value = dataset&.metrics&.[](metric)
      stale = dataset.nil? || dataset.trade_date.nil? || dataset.trade_date < @expected_date || dataset.error_message.present?
      score = @sort == "distance" ? value.to_f.abs : -value.to_f
      [ stale || value.nil? ? 1 : 0, stale || value.nil? ? 0 : score, index ]
    end.map(&:first)
  end
end
