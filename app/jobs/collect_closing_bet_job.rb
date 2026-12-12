class CollectClosingBetJob < ApplicationJob
  queue_as :closing_bet

  def perform(mode)
    ClosingBet::MarketData.new.capture!(mode: mode)
  end
end
