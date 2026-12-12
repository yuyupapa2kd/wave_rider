class EnrichMarketSnapshotJob < ApplicationJob
  queue_as :market_enrichment

  def perform(snapshot_id)
    snapshot = MarketSnapshot.find_by(id: snapshot_id)
    MarketSnapshotCollector.new.enrich!(snapshot) if snapshot
  end
end
