module TechnicalAnalysis
  class Indicators
    # Full history is calculated before the initial visible window is selected.
    # Kiwoom uses exponential smoothing for Stochastics Slow's signal.
    def self.calculate(bars, stochastic: false)
      closes = bars.map { |bar| bar.fetch("close").to_f }
      sma = average(closes, 20)
      fast = exponential(closes, 12)
      slow = exponential(closes, 26)
      macd = closes.each_index.map { |i| fast[i] && slow[i] && fast[i] - slow[i] }
      signal = exponential(macd, 9)
      oscillator = macd.each_index.map { |i| macd[i] && signal[i] && macd[i] - signal[i] }

      if stochastic
        raw_k = bars.each_index.map do |i|
          next if i < 11

          window = bars[(i - 11)..i]
          high = window.map { |bar| bar.fetch("high").to_f }.max
          low = window.map { |bar| bar.fetch("low").to_f }.min
          # No range has no meaningful oscillator value; do not invent a crossover.
          (closes[i] - low) / (high - low) * 100 if high > low
        end
        slow_k = exponential(raw_k, 5)
        slow_d = exponential(slow_k, 5)
      end

      bars.each_with_index.map do |bar, i|
        bar.merge("sma20" => sma[i], "oscillator" => oscillator[i]).tap do |row|
          row.merge!("slow_k" => slow_k[i], "slow_d" => slow_d[i]) if stochastic
        end
      end
    end

    def self.average(values, period)
      values.each_index.map do |i|
        next if i < period - 1

        window = values[(i - period + 1)..i]
        window.sum / period.to_f if window.none?(&:nil?)
      end
    end

    # SMA seed, followed by EMA alpha=2/(N+1). Restart after missing inputs.
    def self.exponential(values, period)
      seed = []
      previous = nil
      values.map do |value|
        if value.nil?
          seed.clear
          previous = nil
        elsif previous
          previous += (value - previous) * 2.0 / (period + 1)
        else
          seed << value
          previous = seed.sum / period.to_f if seed.size == period
        end
      end
    end
  end
end
