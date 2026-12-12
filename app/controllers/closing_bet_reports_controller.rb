class ClosingBetReportsController < ApplicationController
  def show
    @date = Date.iso8601(params[:date])
    @preview = params[:preview].present?
    path = ClosingBet::Screening::ROOT.join(@preview ? "preview-#{@date.iso8601}" : @date.iso8601, "screening.json")
    @packet = path.exist? ? JSON.parse(path.read) : nil
    return unless @packet

    by_ticker = @packet.fetch("universe", []).index_by { |stock| stock["ticker"] }
    @stocks = @packet.fetch("candidates", []).filter_map { |ticker| by_ticker[ticker] }
    @stocks = @stocks.select { |stock| stock["ticker"] == params[:ticker] } if params[:ticker].present?
    @indices = @packet.fetch("indices", []).index_by { |index| index["market_code"] }
  rescue Date::Error
    head :not_found
  end
end
