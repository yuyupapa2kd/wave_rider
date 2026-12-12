class GlobalAssetCollector
  SOURCE = "yahoo_chart"

  def initialize(client: GlobalAssets::YahooChartClient.new, now: Time.current)
    @client = client
    @now = now
  end

  def collect!(trade_date:, snapshot_type:, only_missing: false)
    GlobalAssets::Registry.assets.filter_map do |asset|
      if only_missing
        saved = GlobalAssetSnapshot.find_by(trade_date: trade_date, snapshot_type: snapshot_type, asset_code: asset.fetch(:code))
        next saved if saved && saved.raw_payload["history_window_days"] == 20 && GlobalAssets::PriceHistory.new(saved).call[:points].any?
      end
      collect_asset!(asset, trade_date: trade_date, snapshot_type: snapshot_type)
    rescue StandardError => error
      Rails.logger.warn("글로벌자산 수집 실패: #{asset.fetch(:name)} #{error.message}")
      nil
    end
  end

  private

  attr_reader :client, :now

  def collect_asset!(asset, trade_date:, snapshot_type:)
    quote = client.quote(asset.fetch(:symbol))
    snapshot = GlobalAssetSnapshot.find_or_initialize_by(
      trade_date: trade_date,
      snapshot_type: snapshot_type,
      asset_code: asset.fetch(:code)
    )

    raw_payload = quote.fetch(:raw_payload)
    if client.respond_to?(:history)
      raw_payload = client.history(asset.fetch(:symbol), cutoff: GlobalAssets::PriceHistory.cutoff(trade_date, snapshot_type))
      history = GlobalAssets::PriceHistory.new(GlobalAssetSnapshot.new(
        trade_date: trade_date, snapshot_type: snapshot_type, source_symbol: asset.fetch(:symbol), raw_payload: raw_payload
      )).call
      points = history.fetch(:points)
      raise "스냅샷 기준 시각 이내 가격 없음" if points.empty?

      price = BigDecimal(points.last.fetch(:value).to_s)
      previous = BigDecimal((points[-2] || points.last).fetch(:value).to_s)
      quote = quote.merge(price: price, change_value: price - previous,
        change_rate: previous.zero? ? BigDecimal("0") : (price - previous) / previous * 100)
    end

    snapshot.update!(
      category: asset.fetch(:category),
      category_position: asset.fetch(:category_position),
      position: asset.fetch(:position),
      name: asset.fetch(:name),
      price: quote.fetch(:price),
      change_value: quote.fetch(:change_value),
      change_rate: quote.fetch(:change_rate),
      source: SOURCE,
      source_symbol: asset.fetch(:symbol),
      captured_at: now,
      raw_payload: raw_payload
    )
    snapshot
  end
end
