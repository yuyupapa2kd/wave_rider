class BackfillGlobalAssetChartsJob < ApplicationJob
  queue_as :global_assets

  def perform(trade_date, snapshot_type)
    GlobalAssetCollector.new.collect!(trade_date: Date.parse(trade_date), snapshot_type: snapshot_type, only_missing: true)
  end
end
