module TechnicalAnalysis
  class DatasetBuilder
    def initialize(calendar: Calendar.new)
      @calendar = calendar
    end

    def build(bars, as_of:)
      daily = Indicators.calculate(bars, stochastic: true)
      weekly_bars = bars.group_by { |bar| Date.iso8601(bar.fetch("time")).beginning_of_week }.map do |monday, days|
        {
          "time" => monday.iso8601, "last_session" => days.last.fetch("time"),
          "open" => days.first.fetch("open"), "high" => days.map { |bar| bar.fetch("high") }.max,
          "low" => days.map { |bar| bar.fetch("low") }.min, "close" => days.last.fetch("close"),
          "volume" => days.sum { |bar| bar.fetch("volume") },
          "confirmed" => @calendar.confirmed_week?(monday, as_of)
        }
      end
      weekly = Indicators.calculate(weekly_bars)
      confirmed = weekly.select { |bar| bar.fetch("confirmed") }
      latest = daily.last
      prior_volumes = daily.last(11)[0...-1].map { |bar| bar.fetch("volume") }
      volume_average = prior_volumes.sum / 10.0 if prior_volumes.size == 10
      metrics = {
        "daily_distance" => ratio_change(latest&.fetch("close"), latest&.fetch("sma20")),
        "volume_ratio" => latest && volume_average&.positive? ? latest.fetch("volume") / volume_average : nil,
        "weekly_slope" => ratio_change(confirmed.last&.fetch("sma20"), confirmed[-2]&.fetch("sma20")),
        "weekly_date" => confirmed.last&.fetch("last_session"),
        "weekly_oscillator" => confirmed.last&.fetch("oscillator"),
        "calendar_verified" => @calendar.known?(as_of)
      }
      { daily: daily, weekly: weekly, metrics: metrics }
    end

    private

    def ratio_change(value, base)
      (value / base - 1) * 100 if value && base&.positive?
    end
  end
end
