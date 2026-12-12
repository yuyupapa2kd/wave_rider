class CollectionsController < ApplicationController
  # Retained for old bookmarks: requests can reconcile, never replace stored prices.
  def create
    date = Date.iso8601(params.fetch(:trade_date))
    kind = params.fetch(:snapshot_type)
    raise ArgumentError unless MarketSnapshot::SNAPSHOT_TYPES.key?(kind)
    ReconcileCollectionsJob.perform_later
    redirect_to market_overview_path(trade_date: date, snapshot_type: kind), notice: "자동 수집 상태를 점검합니다. 기존 시세는 변경하지 않습니다."
  rescue ArgumentError, KeyError
    redirect_to market_overview_path, alert: "거래일과 스냅샷을 확인해 주세요."
  end
end
