class SectorStocksController < ApplicationController
  def index
    @history = SectorStockHistoryBuilder.new
    @latest_snapshot = @history.latest_snapshot
    @sector_summaries = @history.sector_summaries
  end

  def show
    @sector = Sector.find(params[:sector_id])
    @history = SectorStockHistoryBuilder.new
    @latest_snapshot = @history.latest_snapshot
    @sector_summaries = @history.sector_summaries
    @items = @history.items_for(@sector)
  end
end
