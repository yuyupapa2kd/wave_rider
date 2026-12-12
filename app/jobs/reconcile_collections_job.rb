class ReconcileCollectionsJob < ApplicationJob
  queue_as :collection_control

  def perform
    CollectionAutomation::Supervisor.new.tick
    # Retry only missing global assets; the collector preserves successful data on failure.
    MarketSnapshot.where(automation_version: 1).where.not(status: "skipped").where("scheduled_at <= ? AND enrichment_deadline > ?", Time.current, Time.current).find_each do |snapshot|
      snapshot.with_lock do
        next if snapshot.global_attempted_at && snapshot.global_attempted_at > 10.minutes.ago
        codes = GlobalAssets::Registry.assets.pluck(:code)
        next if GlobalAssetSnapshot.for_snapshot(snapshot.trade_date, snapshot.snapshot_type).where(asset_code: codes).count >= codes.size
        snapshot.update!(global_attempted_at: Time.current)
        BackfillGlobalAssetChartsJob.perform_later(snapshot.trade_date.iso8601, snapshot.snapshot_type)
      end
    end
  end
end
