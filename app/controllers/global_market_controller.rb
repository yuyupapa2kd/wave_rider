class GlobalMarketController < ApplicationController
  def index
    @trade_date = selected_trade_date
    @snapshot_type = selected_snapshot_type
    @available_dates = (MarketSnapshot.where("trade_date <= ?", Date.current).distinct.pluck(:trade_date) + GlobalAssetSnapshot.where("trade_date <= ?", Date.current).distinct.pluck(:trade_date)).uniq.sort.reverse
    @global_asset_groups = global_asset_groups
  end

  private

  def global_asset_groups
    records = GlobalAssetSnapshot.for_snapshot(@trade_date, @snapshot_type).display_order
    active_codes = GlobalAssets::Registry.assets.pluck(:code)
    active_records = records.select { |record| active_codes.include?(record.asset_code) }
    if records.any? && (active_records.size < active_codes.size || active_records.any? { |record| record.raw_payload["history_window_days"] != 20 })
      key = "global-asset-history/#{@trade_date}/#{@snapshot_type}"
      if Rails.cache.write(key, true, unless_exist: true, expires_in: 10.minutes)
        BackfillGlobalAssetChartsJob.perform_later(@trade_date.iso8601, @snapshot_type)
      end
      @global_history_pending = true
    end
    GlobalAssets::Registry.display_groups(records)
  end

  def selected_trade_date
    return Date.parse(params[:trade_date]) if params[:trade_date].present?

    [ MarketSnapshot.where("trade_date <= ?", Date.current).maximum(:trade_date), GlobalAssetSnapshot.where("trade_date <= ?", Date.current).maximum(:trade_date) ].compact.max || Date.current
  rescue ArgumentError
    Date.current
  end

  def selected_snapshot_type
    return params[:snapshot_type] if MarketSnapshot::SNAPSHOT_TYPES.key?(params[:snapshot_type])

    "intraday"
  end
end
