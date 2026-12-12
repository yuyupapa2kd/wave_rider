require "erb"

module ClosingBet
  # 판단 시점 자료로 고정한 카드용 일봉 SVG. KRX 일봉 캔들 + 120일 고점선 + 통합 거래대금(20일 평균선).
  class CardChart
    WIDTH = 600
    PRICE_TOP = 18
    PRICE_HEIGHT = 170
    VOLUME_TOP = 204
    VOLUME_HEIGHT = 48
    HEIGHT = 274
    LEFT = 8
    RIGHT = 64
    COLORS = { up: "#ff7b87", down: "#78a9ff", line: "#2b3d52", muted: "#a4b3c5", high: "#f0c17b", value: "#4a5f78", avg: "#45c7bb", bg: "#131f30" }.freeze

    # rows: [[날짜, 시가, 고가, 저가, 종가, 통합 거래대금(억)], ...] 오래된 → 최신, 마지막이 판단일
    def initialize(rows, prior_high:, prior_high_date:, value_avg_days: 20)
      @rows = rows
      @prior_high = prior_high
      @prior_high_date = prior_high_date
      @value_avg_days = value_avg_days
    end

    def svg
      return "" if @rows.blank?

      @parts = []
      lows = @rows.map { |row| row[3] }
      highs = @rows.map { |row| row[2] } + [ @prior_high ].compact
      @min = lows.min * 0.98
      @max = highs.max * 1.02
      @step = (WIDTH - LEFT - RIGHT).to_f / @rows.size
      grid
      prior_high_line
      candles
      volume
      labels
      %(<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 #{WIDTH} #{HEIGHT}" width="100%" role="img" aria-label="판단 시점 고정 일봉 차트">) +
        %(<rect width="#{WIDTH}" height="#{HEIGHT}" fill="#{COLORS[:bg]}"/>) + @parts.join + "</svg>"
    end

    private

    def y(price)
      PRICE_TOP + (@max - price) / (@max - @min) * PRICE_HEIGHT
    end

    def x(index)
      LEFT + (index + 0.5) * @step
    end

    def grid
      4.times do |i|
        price = @min + (@max - @min) * i / 3.0
        @parts << line(LEFT, y(price), WIDTH - RIGHT, y(price), COLORS[:line], 0.6)
        @parts << text(WIDTH - RIGHT + 4, y(price) + 4, format_price(price), COLORS[:muted], 10)
      end
    end

    def prior_high_line
      return unless @prior_high

      yy = y(@prior_high)
      @parts << %(<line x1="#{LEFT}" y1="#{yy.round(1)}" x2="#{WIDTH - RIGHT}" y2="#{yy.round(1)}" stroke="#{COLORS[:high]}" stroke-width="1" stroke-dasharray="5 4"/>)
      label = "120일 고점 #{format_price(@prior_high)}#{@prior_high_date ? " (#{@prior_high_date[5..].tr("-", "/")})" : ""}"
      label_width = label.each_char.sum { |char| char.ascii_only? ? 6.4 : 11.0 } + 8
      label_x = WIDTH - RIGHT - label_width - 2
      label_y = yy - 18 < PRICE_TOP ? yy + 4 : yy - 18
      @parts << %(<rect x="#{label_x.round(1)}" y="#{label_y.round(1)}" width="#{label_width.round(1)}" height="15" rx="3" fill="#{COLORS[:bg]}" fill-opacity="0.88"/>)
      @parts << text(label_x + 4, label_y + 11.5, label, COLORS[:high], 11)
      index = @rows.index { |row| row[0] == @prior_high_date }
      @parts << %(<circle cx="#{x(index).round(1)}" cy="#{yy.round(1)}" r="3" fill="#{COLORS[:high]}"/>) if index
    end

    def candles
      width = [ @step * 0.62, 1.2 ].max
      @rows.each_with_index do |(_, open, high, low, close), index|
        color = close >= open ? COLORS[:up] : COLORS[:down]
        top, bottom = [ y(open), y(close) ].minmax
        @parts << line(x(index), y(high), x(index), y(low), color, 1)
        @parts << %(<rect x="#{(x(index) - width / 2).round(2)}" y="#{top.round(2)}" width="#{width.round(2)}" height="#{[ bottom - top, 1 ].max.round(2)}" fill="#{color}"/>)
      end
      last = @rows.size - 1
      @parts << %(<rect x="#{(x(last) - @step).round(1)}" y="#{(y(@rows.last[2]) - 4).round(1)}" width="#{(@step * 2).round(1)}" height="#{(y(@rows.last[3]) - y(@rows.last[2]) + 8).round(1)}" fill="none" stroke="#{COLORS[:high]}" stroke-width="1"/>)
    end

    def volume
      values = @rows.map { |row| row[5].to_f }
      peak = [ values.max, 1 ].max
      values.each_with_index do |value, index|
        height = value / peak * VOLUME_HEIGHT
        color = index == values.size - 1 ? COLORS[:high] : COLORS[:value]
        @parts << %(<rect x="#{(x(index) - [ @step * 0.31, 0.6 ].max).round(2)}" y="#{(VOLUME_TOP + VOLUME_HEIGHT - height).round(2)}" width="#{[ @step * 0.62, 1.2 ].max.round(2)}" height="#{height.round(2)}" fill="#{color}"/>)
      end
      points = values.each_index.filter_map do |index|
        window = values[[ index - @value_avg_days, 0 ].max...index]
        next if window.size < @value_avg_days

        "#{x(index).round(1)},#{(VOLUME_TOP + VOLUME_HEIGHT - window.sum / window.size / peak * VOLUME_HEIGHT).round(1)}"
      end
      @parts << %(<polyline points="#{points.join(" ")}" fill="none" stroke="#{COLORS[:avg]}" stroke-width="1.2"/>) if points.size > 1
      @parts << text(WIDTH - RIGHT + 4, VOLUME_TOP + 10, "거래대금", COLORS[:muted], 10)
      @parts << text(WIDTH - RIGHT + 4, VOLUME_TOP + 23, "(통합)", COLORS[:muted], 10)
      @parts << text(WIDTH - RIGHT + 4, VOLUME_TOP + 40, "─ #{@value_avg_days}일 평균", COLORS[:avg], 9)
    end

    def labels
      { 0 => "start", @rows.size / 2 => "middle", @rows.size - 1 => "end" }.each do |index, anchor|
        @parts << text(x(index), HEIGHT - 6, @rows[index][0][2..].tr("-", "/"), COLORS[:muted], 10, anchor: anchor)
      end
    end

    def line(x1, y1, x2, y2, color, width)
      %(<line x1="#{x1.round(1)}" y1="#{y1.round(1)}" x2="#{x2.round(1)}" y2="#{y2.round(1)}" stroke="#{color}" stroke-width="#{width}"/>)
    end

    def text(xx, yy, value, color, size, anchor: "start")
      %(<text x="#{xx.round(1)}" y="#{yy.round(1)}" fill="#{color}" font-size="#{size}" text-anchor="#{anchor}" font-family="-apple-system, 'Apple SD Gothic Neo', sans-serif">#{ERB::Util.html_escape(value)}</text>)
    end

    def format_price(value)
      value >= 1000 ? value.round.to_s.reverse.scan(/\d{1,3}/).join(",").reverse : value.round(1).to_s
    end
  end
end
