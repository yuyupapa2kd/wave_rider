module GlobalAssets
  class PriceHistory
    def self.cutoff(trade_date, snapshot_type)
      date = trade_date.to_date
      Time.zone.local(date.year, date.month, date.day, snapshot_type == "closing" ? 16 : 14, snapshot_type == "closing" ? 0 : 30)
    end

    def initialize(snapshot)
      @snapshot = snapshot
    end

    def call
      return { points: [], status: "저장된 데이터 없음" } unless @snapshot

      raw = @snapshot.raw_payload
      zone_name = raw.dig("meta", "exchangeTimezoneName")
      return { points: [], status: "가격 기준 시각 자료 없음" } unless zone_name.present?

      zone = ActiveSupport::TimeZone[zone_name]
      return { points: [], status: "시장 시간대 확인 불가" } unless zone

      cutoff = self.class.cutoff(@snapshot.trade_date, @snapshot.snapshot_type)
      last_date = cutoff.in_time_zone(zone).to_date
      first_date = last_date - 19
      rows = {}
      closes = raw.dig("indicators", "quote", 0, "close").to_a
      raw.fetch("timestamp", []).each_with_index do |timestamp, index|
        next unless closes[index].is_a?(Numeric) && closes[index].finite?

        local = Time.at(timestamp).in_time_zone(zone)
        date = local.to_date
        completed_at = completion_time(date, zone)
        next unless date.between?(first_date, last_date) && completed_at <= cutoff

        rows[date.to_s] = { time: date.to_s, value: closes[index], observed_at: completed_at.iso8601, pending: false }
      end
      raw.fetch("observations", []).each do |observation|
        next unless observation["timestamp"].is_a?(Numeric) && observation["price"].is_a?(Numeric) && observation["price"].finite?

        at = Time.at(observation["timestamp"]).in_time_zone(zone)
        next unless at <= cutoff && at.to_date.between?(first_date, last_date)
        next if rows[at.to_date.to_s] && Time.iso8601(rows[at.to_date.to_s][:observed_at]) > at

        rows[at.to_date.to_s] = { time: at.to_date.to_s, value: observation["price"], observed_at: at.iso8601, pending: completion_time(at.to_date, zone) > cutoff }
      end
      observed = raw.dig("meta", "regularMarketTime")
      price = raw.dig("meta", "regularMarketPrice")
      if observed.is_a?(Numeric) && price.is_a?(Numeric) && price.finite?
        at = Time.at(observed).in_time_zone(zone)
        if at <= cutoff && at.to_date.between?(first_date, last_date) && (!rows[at.to_date.to_s] || Time.iso8601(rows[at.to_date.to_s][:observed_at]) <= at)
          rows[at.to_date.to_s] = { time: at.to_date.to_s, value: price, observed_at: at.iso8601, pending: completion_time(at.to_date, zone) > cutoff }
        end
      end
      points = rows.values.sort_by { |point| point[:time] }
      { points: points, status: points.empty? ? "해당 시점 자료 없음" : "", timezone: zone_name,
        incomplete: points.none? { |point| point[:time] == last_date.to_s },
        currency: raw.dig("meta", "currency") }
    end

    private

    def completion_time(date, zone)
      if %w[^IXIC ^DJI ^GSPC ^SOX ^KS11 ^KQ11].include?(@snapshot.source_symbol)
        korean = @snapshot.source_symbol.start_with?("^K")
        zone.local(date.year, date.month, date.day, korean ? 15 : 16, korean ? 30 : 0)
      else
        # Daily timestamps denote session starts. The next midnight avoids
        # using unfinished futures, FX or crypto closes as historical facts.
        (date + 1).in_time_zone(zone)
      end
    end
  end
end
