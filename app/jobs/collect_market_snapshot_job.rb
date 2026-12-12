class CollectMarketSnapshotJob < ApplicationJob
  queue_as :market_core
  retry_on Kiwoom::ApiError, Net::ReadTimeout, Net::OpenTimeout, wait: 2.seconds, attempts: 3

  def perform(snapshot_type, trade_date = nil)
    date = Date.iso8601(trade_date || (enqueued_at || Time.current).in_time_zone.to_date.iso8601)
    snapshot = MarketSnapshotCollector.new(client: Kiwoom::Client.new(priority: :critical)).collect!(trade_date: date, snapshot_type: snapshot_type, core_only: true)
    if snapshot.core_received_at && snapshot.status != "success"
      EnrichMarketSnapshotJob.perform_later(snapshot.id)
      BackfillGlobalAssetChartsJob.perform_later(date.iso8601, snapshot_type)
    end
  end
end
