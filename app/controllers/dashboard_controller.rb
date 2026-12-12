class DashboardController < ApplicationController
  def index
    if params[:trade_date].present? || params[:snapshot_type].present?
      redirect_to market_overview_path(params.permit(:trade_date, :snapshot_type).to_h)
    end
  end
end
