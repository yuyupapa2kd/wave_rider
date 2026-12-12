require "vips"

class JournalChartRenderer
  def initialize(bars, timeframe:)
    @timeframe = timeframe
    last = Date.iso8601(bars.last.fetch("time"))
    cutoff = timeframe == "weekly" ? last - 2.years : last - 6.months
    @bars = bars.select { |bar| bar.fetch("time") >= cutoff.iso8601 }
  end

  def png
    Vips::Image.svgload_buffer(svg).pngsave_buffer
  end

  private

  def svg
    @shapes = []
    @left = 22.0
    @width = 916.0
    @step = @width / @bars.size
    price_panel
    volume_panel
    top = 382
    if @timeframe == "daily"
      indicator_panel(top, 90, %w[slow_k slow_d], [ "#ea9b23", "#945ec7" ], fixed_range: [ 0, 100 ])
      top += 100
    end
    indicator_panel(top, 100, [ "oscillator" ], [ "#97cbe3" ], histogram: true)
    height = top + 142
    "<svg xmlns='http://www.w3.org/2000/svg' width='960' height='#{height}' viewBox='0 0 960 #{height}'><rect width='960' height='#{height}' fill='white'/>#{@shapes.join}<text x='22' y='#{height - 12}' font-family='sans-serif' font-size='13' fill='#687782'>#{@bars.first.fetch('time')} — #{@bars.last.fetch('time')} · KRX</text></svg>"
  end

  def price_panel
    values = @bars.flat_map { |bar| [ bar["low"], bar["high"], bar["sma20"] ] }.compact
    low, high = values.minmax
    y = scale(low, high, 20, 260)
    grid(20, 260)
    @bars.each_with_index do |bar, i|
      color = bar["close"] >= bar["open"] ? "#dc3545" : "#2563eb"
      color = bar["close"] >= bar["open"] ? "#a855f7" : "#0d9488" if bar["confirmed"] == false
      x = x_at(i)
      line(x, y.call(bar["high"]), x, y.call(bar["low"]), color)
      top, bottom = [ y.call(bar["open"]), y.call(bar["close"]) ].minmax
      rect(x - @step * 0.3, top, [ @step * 0.6, 1 ].max, [ bottom - top, 1 ].max, color)
    end
    polyline("sma20", y, "#e8a028")
  end

  def volume_panel
    top = 292
    grid(top, 76)
    maximum = @bars.map { |bar| bar.fetch("volume") }.max
    @bars.each_with_index do |bar, i|
      height = maximum.positive? ? bar.fetch("volume") / maximum.to_f * 70 : 0
      rect(x_at(i) - @step * 0.3, top + 76 - height, [ @step * 0.6, 1 ].max, height, bar["close"] >= bar["open"] ? "#ef9a9a" : "#93b7f7")
    end
  end

  def indicator_panel(top, height, keys, colors, fixed_range: nil, histogram: false)
    grid(top, height)
    values = @bars.flat_map { |bar| keys.map { |key| bar[key] } }.compact
    return if values.empty?

    low, high = fixed_range || [ [ values.min, 0 ].min, [ values.max, 0 ].max ]
    y = scale(low, high, top + 5, height - 10)
    if histogram
      baseline = y.call(0)
      line(@left, baseline, @left + @width, baseline, "#bac5d1")
      @bars.each_with_index do |bar, i|
        value = bar[keys.first]
        next if value.nil?

        value_y = y.call(value)
        rect(x_at(i) - @step * 0.3, [ baseline, value_y ].min, [ @step * 0.6, 1 ].max, [ (value_y - baseline).abs, 1 ].max, value >= 0 ? "#efb291" : "#97cbe3")
      end
    else
      [ 20, 80 ].each { |value| line(@left, y.call(value), @left + @width, y.call(value), "#d4dbe5") }
      keys.zip(colors).each { |key, color| polyline(key, y, color) }
    end
  end

  def scale(low, high, top, height)
    span = [ high - low, 1.0 ].max
    ->(value) { top + height - (value - low) / span.to_f * height }
  end

  def x_at(index)
    @left + (index + 0.5) * @step
  end

  def grid(top, height)
    4.times { |i| line(@left, top + height * i / 3.0, @left + @width, top + height * i / 3.0, "#edf0f4") }
  end

  def line(x1, y1, x2, y2, color)
    @shapes << "<line x1='#{x1}' y1='#{y1}' x2='#{x2}' y2='#{y2}' stroke='#{color}' stroke-width='1'/>"
  end

  def rect(x, y, width, height, color)
    @shapes << "<rect x='#{x}' y='#{y}' width='#{width}' height='#{height}' fill='#{color}'/>"
  end

  def polyline(key, y, color)
    @bars.each_with_index.chunk { |bar, _i| !bar[key].nil? }.each do |valid, points|
      next unless valid

      coords = points.map { |bar, i| "#{x_at(i)},#{y.call(bar[key])}" }.join(" ")
      @shapes << "<polyline points='#{coords}' fill='none' stroke='#{color}' stroke-width='2'/>"
    end
  end
end
