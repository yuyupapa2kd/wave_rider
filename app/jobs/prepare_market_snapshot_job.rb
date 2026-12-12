class PrepareMarketSnapshotJob < ApplicationJob
  queue_as :market_core

  def perform(snapshot_id)
    snapshot = MarketSnapshot.find_by(id: snapshot_id)
    MarketSnapshotCollector.new(client: Kiwoom::Client.new(priority: :critical)).prepare!(snapshot) if snapshot
  end
end
