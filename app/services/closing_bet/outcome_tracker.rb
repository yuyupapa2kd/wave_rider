require "json"
require "fileutils"

module ClosingBet
  # 종가배팅 후보(정식·관찰)의 D+1~D+3 결과. 기준가는 D0 KRX 정규장 종가(ka11081), 장 초반 시각별 가격은 D+1 1분봉.
  class OutcomeTracker
    ROOT = MarketData::ROOT
    TIMES = %w[09:05 09:15 09:30 10:00].freeze
    LOOKBACK_DAYS = 14

    def initialize(client: Kiwoom::Client.new(request_delay: 0.35), now: Time.current, calendar: TechnicalAnalysis::Calendar.new)
      @client, @now, @calendar = client, now, calendar
      @market_data = MarketData.new(client: client, now: now)
    end

    def run!
      today = @now.to_date
      items, errors = [], []
      packets.each do |path, packet|
        state_path = path.dirname.join("outcomes.json")
        previous = state_path.exist? ? JSON.parse(state_path.read).fetch("items", []).index_by { |item| item["ticker"] } : {}
        by_ticker = packet.fetch("universe").index_by { |stock| stock["ticker"] }
        results = packet.fetch("candidates", []).filter_map do |ticker|
          stock = by_ticker[ticker]
          next unless stock && stock["metrics"]
          next previous[ticker] if previous.dig(ticker, "tracking") == "완료"

          track(packet["trade_date"], stock)
        rescue StandardError => error
          errors << "#{packet["trade_date"]} #{ticker}: #{error.class}: #{error.message}".truncate(220)
          previous[ticker]
        end
        write(state_path, { trade_date: packet["trade_date"], updated_at: Time.current.iso8601, items: results })
        items.concat(results)
      end
      out = ROOT.join("outcomes", "#{today.iso8601}.json")
      FileUtils.mkdir_p(out.dirname)
      write(out, { generated_at: Time.current.iso8601, items: items, errors: errors })
    end

    # ---- 순수 계산 (테스트 대상) ----

    # bars: [{ "start" => "09:00", "open", "high", "low", "close" }] D+1 정규장 1분봉(시작 시각 기준)
    def self.intraday(bars, base)
      return {} if bars.empty?

      open = bars.first.fetch("open")
      # 1분봉 시작 시각 기준: clock 시각의 가격 = clock 이전에 시작해 clock까지 끝난 마지막 봉의 종가
      at = ->(clock) { bars.select { |bar| bar["start"] < clock }.last&.fetch("close") }
      times = TIMES.to_h { |clock| [ clock, (price = at.call(clock)) && pct(price, base) ] }
      top = bars.max_by { |bar| bar.fetch("high") }
      early = bars.select { |bar| bar["start"] < "10:00" }
      p0905 = at.call("09:05")
      { "times" => times, "first5m" => p0905.nil? ? nil : (p0905 > open ? "양봉" : p0905 < open ? "음봉" : "보합"),
        "high_time" => top["start"], "early_high_pct" => early.empty? ? nil : pct(early.map { |bar| bar.fetch("high") }.max, base),
        "p0930_vs_open" => (price = at.call("09:30")) && pct(price, open) }
    end

    def self.pattern_d1(gap, intraday)
      return nil if gap.nil? || intraday.blank?

      early_high = intraday["early_high_pct"]
      if gap >= 2
        intraday["p0930_vs_open"].to_f < 0 ? "A 갭상승→밀림" : "B 갭상승→추가상승"
      elsif gap > -2
        early_high.to_f >= 3 ? "C 보합출발→상승" : "D 보합출발→약세"
      else
        early_high.to_f >= 0 ? "E 갭하락→회복" : "F 갭하락→지속"
      end
    end

    def self.pattern_3d(d1_close, d3_close)
      return nil if d1_close.nil? || d3_close.nil?

      if d1_close > 0
        d3_close > 0 ? "상승 유지" : "되돌림"
      else
        d3_close > 0 ? "반등" : "하락 지속"
      end
    end

    def self.pct(price, base)
      base.to_f.positive? && price ? ((price / base.to_f - 1) * 100).round(2) : nil
    end

    private

    def packets
      Dir[ROOT.join("20*-*-*", "screening.json").to_s].sort.filter_map do |file|
        path = Pathname.new(file)
        folder = path.dirname.basename.to_s
        next unless folder.match?(/\A\d{4}-\d{2}-\d{2}\z/)

        date = Date.iso8601(folder)
        next if date < @now.to_date - LOOKBACK_DAYS || date >= @now.to_date

        packet = JSON.parse(path.read)
        next unless %w[ready partial].include?(packet["status"]) && !packet["preview"]

        [ path, packet ]
      end
    end

    def track(trade_date, stock)
      ticker = stock.fetch("ticker")
      bars = daily(ticker)
      index = bars.index { |bar| bar["time"] == trade_date }
      raise "판단일 일봉 없음" unless index

      base = bars[index].fetch("close")
      after = bars[(index + 1)..].first(3)
      days = after.map do |bar|
        { "date" => bar["time"], "open" => self.class.pct(bar["open"], base), "high" => self.class.pct(bar["high"], base),
          "low" => self.class.pct(bar["low"], base), "close" => self.class.pct(bar["close"], base) }
      end
      d1, d2, d3 = days
      intraday = d1 ? self.class.intraday(minute_bars(ticker, Date.iso8601(d1["date"])), base) : {}
      gap = d1&.fetch("open")
      exits = { "시가" => gap }.merge(intraday.fetch("times", {})).merge("D+1 종가" => d1&.fetch("close"), "D+2 종가" => d2&.fetch("close"), "D+3 종가" => d3&.fetch("close")).compact
      pattern_d1 = self.class.pattern_d1(gap, intraday)
      pattern_3d = self.class.pattern_3d(d1&.fetch("close"), d3&.fetch("close"))
      limit_up_close = index.positive? && base >= Screening.limit_up_price(bars[index - 1].fetch("close"))
      actual = actual_trade(ticker, Date.iso8601(trade_date))
      highs = days.map { |day| day["high"] }
      lows = days.map { |day| day["low"] }
      tracking = d3 ? "완료" : d2 ? "D+2" : d1 ? "D+1" : "대기"
      times = intraday.fetch("times", {})
      {
        "trade_date" => trade_date, "ticker" => ticker, "name" => stock["name"], "grade" => stock["grade"], "close_d0" => base,
        "limit_up_close" => limit_up_close, "d1" => d1&.merge(intraday.slice("times", "first5m", "high_time")), "d2" => d2, "d3" => d3,
        "pattern_d1" => pattern_d1, "pattern_3d" => pattern_3d, "exits" => exits, "actual" => actual, "tracking" => tracking,
        "updated_at" => Time.current.iso8601,
        "fields" => {
          "close_d0" => base, "limit_up_close" => limit_up_close, "gap_d1_pct" => gap, "d1_first5m" => intraday["first5m"],
          "d1_0905_pct" => times["09:05"], "d1_0915_pct" => times["09:15"], "d1_0930_pct" => times["09:30"], "d1_1000_pct" => times["10:00"],
          "d1_high_pct" => d1&.fetch("high"), "d1_high_time" => intraday["high_time"], "d1_low_pct" => d1&.fetch("low"),
          "d1_close_pct" => d1&.fetch("close"), "d2_close_pct" => d2&.fetch("close"), "d3_close_pct" => d3&.fetch("close"),
          "max_gain_3d_pct" => highs.compact.max, "max_loss_3d_pct" => lows.compact.min, "pattern_d1" => pattern_d1, "pattern_3d" => pattern_3d,
          "picked" => actual.present?, "actual_entry_price" => actual&.fetch("entry_price"), "actual_exit_price" => actual&.fetch("exit_price"),
          "actual_exit_time" => actual&.fetch("exit_time"), "actual_return_pct" => actual&.fetch("return_pct"), "tracking" => tracking
        }
      }
    end

    # KRX 정규장 일봉(ka11081, 공식 종가). 오늘 장이 끝나기 전이면 오늘 일봉은 결과로 쓰지 않는다.
    def daily(ticker)
      rows = @client.post("/api/dostk/chart", "ka11081", { stk_cd: ticker, base_dt: @now.strftime("%Y%m%d"), upd_stkpc_tp: "1" })
                    .fetch("result_list", [])
      closed = !@calendar.session?(@now.to_date) || @now >= @calendar.collection_time(@now.to_date) - 20.minutes
      rows.map do |row|
        { "time" => Date.strptime(row.fetch("dt"), "%Y%m%d").iso8601, "open" => number(row["open_pric"]), "high" => number(row["high_pric"]),
          "low" => number(row["low_pric"]), "close" => number(row["cur_prc"]) }
      end.select { |bar| bar["low"].positive? && (bar["time"] < @now.to_date.iso8601 || (closed && bar["time"] == @now.to_date.iso8601)) }
         .uniq { |bar| bar["time"] }.sort_by { |bar| bar["time"] }
    end

    def minute_bars(ticker, date)
      @market_data.minute_bars(ticker, date, date).filter_map do |row|
        stamp = row.fetch("cntr_tm")
        next unless stamp.start_with?(date.strftime("%Y%m%d"))

        clock = "#{stamp[8, 2]}:#{stamp[10, 2]}"
        next unless clock >= "09:00" && clock < "15:20"

        { "start" => clock, "open" => number(row["open_pric"]), "high" => number(row["high_pric"]), "low" => number(row["low_pric"]), "close" => number(row["cur_prc"]) }
      end.uniq { |bar| bar["start"] }.sort_by { |bar| bar["start"] }
    end

    def actual_trade(ticker, trade_date)
      stock = Stock.find_by(ticker: ticker)
      return unless stock

      journal = TradingJournal.where(stock: stock, strategy: "closing").joins(:journal_entries)
                              .where(journal_entries: { side: "buy", trade_date: trade_date }).order(:id).last
      return unless journal

      buy = journal.journal_entries.where(side: "buy", trade_date: trade_date).order(:position, :id).first
      sell = journal.journal_entries.where(side: "sell").where("trade_date >= ?", trade_date).order(:trade_date, :position, :id).first
      entry, exit = buy&.price&.to_f, sell&.price&.to_f
      { "entry_price" => entry, "exit_price" => exit, "exit_time" => sell && [ sell.trade_date.iso8601, sell.trade_time ].compact.join(" "),
        "return_pct" => entry && exit ? self.class.pct(exit, entry) : nil }
    end

    def number(value)
      value.to_s.delete(",").strip.to_f.abs
    end

    def write(path, data)
      temp = Pathname.new("#{path}.#{Process.pid}.tmp")
      temp.write(JSON.pretty_generate(data))
      File.rename(temp, path)
      path
    end
  end
end
