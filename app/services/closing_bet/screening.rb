require "json"
require "fileutils"

module ClosingBet
  # 15:00 종가배팅 판정 자료. 거래대금 상위 100(통합)에 체크리스트 v1을 수치로 계산해 JSON으로 남긴다.
  # 거래대금(대상·2번)은 통합(KRX+NXT), 캔들 모양(1·3·5번)은 KRX 정규장 일봉 기준이다.
  class Screening
    VERSION = "closing-bet-screening-v1"
    CHECKLIST_VERSION = "cb-checklist-v1"
    ROOT = MarketData::ROOT
    RULES = {
      universe_size: 100,
      body_min_pct: 10.0,
      change_min_pct: 10.0,
      prior_high_days: 120,
      prior_high_ratio_min: 0.95,
      value_avg_days: 20,
      value_ratio_min: 5.0,
      wick_ratio_max: 0.15,
      adjust_days_min: 20,
      adjust_drawdown_max_pct: -15.0,
      flow_days: 10,
      flow_buy_days_min: 6,
      watch_change_min_pct: 10.0,
      watch_ratio_min: 3.0,
      detail_change_min_pct: 5.0,
      chart_days: 130
    }.freeze
    WINDOW = { "prelim" => [ "14:30", "14:55" ], "final" => [ "14:55", "15:25" ] }.freeze
    INDEX = { "0" => { code: "001", name: "코스피", market: "0" }, "10" => { code: "101", name: "코스닥", market: "1" } }.freeze
    EXCLUDED_STATE = /관리|정리매매|거래정지/

    def initialize(client: Kiwoom::Client.new(request_delay: 0.35, priority: :critical), now: Time.current, calendar: TechnicalAnalysis::Calendar.new)
      @client, @now, @calendar = client, now, calendar
      @market_data = MarketData.new(client: client, now: now)
    end

    def run!(mode: "final", preview: false)
      raise ArgumentError, "알 수 없는 모드: #{mode}" unless WINDOW.key?(mode)
      date = @now.to_date
      directory = ROOT.join(preview ? "preview-#{date.iso8601}" : date.iso8601)
      FileUtils.mkdir_p(directory)
      path = directory.join(mode == "final" ? "screening.json" : "screening-#{mode}.json")
      return path if path.exist? && !preview

      File.open(ROOT.join("screening.lock"), File::RDWR | File::CREAT) do |lock|
        raise "다른 판정 작업 실행 중" unless lock.flock(File::LOCK_EX | File::LOCK_NB)

        packet = { version: VERSION, checklist_version: CHECKLIST_VERSION, rules: RULES, mode: mode, preview: preview,
                   trade_date: date.iso8601, decision_time: @now.iso8601, started_at: Time.current.iso8601,
                   basis: { ranking: "키움 통합(KRX+NXT) 거래대금 순위(ka10032, NXT 장전 포함 당일 누적)",
                            value_ratio: "통합 당일 누적 ÷ 통합 전체 세션 일거래대금 20일 평균(ka10081 _AL)",
                            candle: "KRX 정규장 수정주가 일봉(ka11081, 공식 종가)" },
                   status: "collecting", errors: [] }
        unless preview
          # 달력(휴장일·주말) → 실제 당일 시세 존재 여부 순으로 거래일을 확인한다.
          if (@calendar.known?(date) && !@calendar.session?(date)) || !@client.trading_day?(date)
            packet[:status] = "holiday"
            return write(path, packet)
          end
          check_window!(mode)
        end

        packet[:ranking_requested_at] = Time.current.iso8601
        ranking = @market_data.pages("ka10032", "/api/dostk/rkinfo", { mrkt_tp: "000", mang_stk_incls: "0", stex_tp: "3" }, "trde_prica_upper") { |rows| rows.size >= 250 }
        packet[:ranking_received_at] = Time.current.iso8601
        packet[:indices] = index_quotes
        masters = masters_for(date)
        universe = ranking.filter_map do |row|
          ticker = row.fetch("stk_cd").delete_prefix("A").split("_").first
          meta = masters[ticker]
          next unless meta && self.class.screenable?(meta)
          { "ticker" => ticker, "kiwoom_rank" => row["now_rank"].to_i, "name" => meta["name"].presence || row["stk_nm"].to_s.strip,
            "market" => meta["marketCode"] == "0" ? "코스피" : "코스닥", "market_code" => meta["marketCode"], "industry" => meta["upName"],
            "warning" => warning_text(meta), "trade_value_eok" => round(number(row["trde_prica"]) / 100.0, 1),
            "change_pct" => number(row["flu_rt"]), "price_combined" => number(row["cur_prc"]).abs }
        end.uniq { |stock| stock["ticker"] }.first(RULES[:universe_size])
        universe.each_with_index { |stock, index| stock["rank"] = index + 1 }

        data_date = preview ? nil : date
        universe.each do |stock|
          next if stock["change_pct"] < RULES[:detail_change_min_pct]
          detail!(stock, date, data_date, packet)
        rescue StandardError => error
          stock["error"] = "#{error.class}: #{error.message}".truncate(200)
          packet[:errors] << "#{stock["ticker"]} #{stock["name"]}: #{stock["error"]}"
        end

        indices = packet[:indices].index_by { |index| index[:market_code] }
        universe.each do |stock|
          next unless stock["metrics"]
          stock["index_change_pct"] = indices[stock["market_code"]]&.dig(:change_pct)
          stock["checks"] = self.class.classify(stock["metrics"], stock["index_change_pct"])
          stock["grade"] = self.class.grade(stock["metrics"], stock["checks"])
          next unless %w[정식후보 관찰군].include?(stock["grade"])

          enrich_candidate!(stock, packet)
          stock["checks"] = self.class.classify(stock["metrics"], stock["index_change_pct"])
          stock["score"] = self.class.score(stock["checks"])
          stock["sector"] = Stock.find_by(ticker: stock["ticker"])&.sector_on(date)&.name
        rescue StandardError => error
          stock["error"] = "#{error.class}: #{error.message}".truncate(200)
          packet[:errors] << "#{stock["ticker"]} #{stock["name"]}: #{stock["error"]}"
        end

        packet[:data_date] = universe.filter_map { |stock| stock.dig("metrics", "data_date") }.max
        packet[:universe] = universe
        packet[:candidates] = universe.select { |stock| %w[정식후보 관찰군].include?(stock["grade"]) }
                                      .sort_by { |stock| [ stock["grade"] == "정식후보" ? 0 : 1, -(stock["score"] || 0), -(stock.dig("metrics", "value_ratio") || 0) ] }
                                      .map { |stock| stock["ticker"] }
        packet[:counts] = { universe: universe.size, detailed: universe.count { |stock| stock["metrics"] },
                            formal: universe.count { |stock| stock["grade"] == "정식후보" }, watch: universe.count { |stock| stock["grade"] == "관찰군" } }
        packet[:status] = packet[:errors].empty? ? "ready" : "partial"
        packet[:completed_at] = Time.current.iso8601
        write(path, packet)
      end
    rescue StandardError => error
      write(directory.join("screening-#{mode}-error.json"), { at: Time.current.iso8601, error: "#{error.class}: #{error.message}" }) if directory
      raise
    end

    # ---- 순수 계산 (테스트 대상) ----

    def self.screenable?(meta)
      return false unless %w[0 10].include?(meta["marketCode"])
      return false if meta["auditInfo"].to_s.empty? || meta["auditInfo"].to_s.match?(EXCLUDED_STATE) || meta["state"].to_s.match?(EXCLUDED_STATE)
      return false if meta["upSizeName"].to_s.empty?

      !meta["name"].to_s.match?(/스팩|SPAC|우$|우[BC]$|우선주/i)
    end

    # bars: KRX 일봉(오래된 → 최신, 마지막이 판단일), values: 통합 일봉 거래대금(억) {날짜 => 값}
    def self.metrics(bars, values, today_value_eok, rules: RULES)
      today = bars.last
      history = bars[0...-1]
      raise "일봉 부족" if history.empty?

      prev_close = history.last.fetch("close")
      price, open, high, low = today.values_at("close", "open", "high", "low")
      window = history.last(rules[:prior_high_days])
      top = window.max_by { |bar| bar.fetch("high") }
      top_index = history.rindex { |bar| bar.fetch("high") == top.fetch("high") && window.include?(bar) }
      after = history[(top_index + 1)..] || []
      bottom = after.min_by { |bar| bar.fetch("low") }
      value_days = history.last(rules[:value_avg_days]).filter_map { |bar| values[bar.fetch("time")] }
      value_avg = value_days.empty? ? nil : value_days.sum / value_days.size
      closes = bars.map { |bar| bar.fetch("close") }
      ma5 = closes.last(5).sum / [ closes.last(5).size, 1 ].max
      ma20 = closes.size >= 20 ? closes.last(20).sum / 20 : nil

      {
        "data_date" => today.fetch("time"), "prev_close" => prev_close, "open" => open, "high" => high, "low" => low, "price" => price,
        "change_pct" => round((price / prev_close - 1) * 100), "body_pct" => round((price - open) / prev_close * 100),
        "prior_high" => top.fetch("high"), "prior_high_date" => history[top_index].fetch("time"),
        "prior_high_ratio" => round(price / top.fetch("high"), 4), "history_days" => window.size,
        "days_since_high" => after.size + 1, "drawdown_pct" => bottom ? round((bottom.fetch("low") / top.fetch("high") - 1) * 100) : 0.0,
        "drawdown_date" => bottom&.fetch("time"),
        "value_avg_eok" => value_avg && round(value_avg, 1), "today_value_eok" => today_value_eok,
        "value_ratio" => value_avg&.positive? && today_value_eok ? round(today_value_eok / value_avg, 1) : nil,
        "upper_wick_ratio" => high > low ? round((high - price) / (high - low), 3) : 0.0,
        "upper_wick_pct" => round((high / price - 1) * 100), "from_high_pct" => round((price / high - 1) * 100),
        "ma5_above" => price >= ma5, "ma20_above" => ma20 ? price >= ma20 : nil,
        "ma20_disparity" => ma20 ? round(price / ma20 * 100, 1) : nil,
        "limit_up_price" => limit_up_price(prev_close), "limit_up" => price >= limit_up_price(prev_close)
      }
    end

    def self.flow_summary(rows, before:, days: RULES[:flow_days])
      recent = rows.select { |row| row.fetch(:date) < before }.sort_by { |row| row.fetch(:date) }.last(days)
      actors = { "foreign" => :foreign, "institution" => :institution, "pension" => :pension }
      summary = actors.to_h do |name, key|
        values = recent.map { |row| row.fetch(key) }
        [ name, { "buy_days" => values.count(&:positive?), "sum" => values.sum } ]
      end
      summary.merge("days" => recent.size, "rows" => recent.reverse.map { |row| row.slice(:date, :institution, :pension, :foreign, :individual).transform_keys(&:to_s).merge("date" => row.fetch(:date).iso8601) })
    end

    def self.classify(metrics, index_change_pct, rules: RULES)
      flows = metrics["flows"]
      {
        "c1" => metrics["body_pct"] >= rules[:body_min_pct] && metrics["change_pct"] >= rules[:change_min_pct] && metrics["prior_high_ratio"] >= rules[:prior_high_ratio_min],
        "c2" => metrics["value_ratio"].nil? ? nil : metrics["value_ratio"] >= rules[:value_ratio_min],
        "c3" => metrics["upper_wick_ratio"] <= rules[:wick_ratio_max],
        "c5" => metrics["days_since_high"] >= rules[:adjust_days_min] && metrics["drawdown_pct"] <= rules[:adjust_drawdown_max_pct],
        "c6" => flows && flows["days"].to_i >= rules[:flow_days] ? flows.values_at("foreign", "institution", "pension").any? { |actor| actor["buy_days"] >= rules[:flow_buy_days_min] } : nil,
        "c7" => index_change_pct.nil? ? nil : index_change_pct.positive?
      }
    end

    def self.grade(metrics, checks, rules: RULES)
      return "정식후보" if checks["c1"] && checks["c2"]
      return "관찰군" if metrics["change_pct"] >= rules[:watch_change_min_pct] && metrics["value_ratio"].to_f >= rules[:watch_ratio_min]

      "대상"
    end

    def self.score(checks)
      checks.values_at("c3", "c5", "c6", "c7").count(true)
    end

    # KRX 호가단위(2023~) 기준 상한가
    def self.limit_up_price(prev_close)
      raw = prev_close * 1.3
      tick = case raw
             when ...2_000 then 1
             when ...5_000 then 5
             when ...20_000 then 10
             when ...50_000 then 50
             when ...200_000 then 100
             when ...500_000 then 500
             else 1_000
             end
      (raw / tick).floor * tick
    end

    def self.round(value, digits = 2)
      value&.to_f&.round(digits)
    end

    private

    # 캔들 = KRX 정규장(ka11081, 공식 종가 기준). 장중에 당일 봉이 없으면 ka10081 당일 봉(장 마감 전이라 정규장과 동일)으로 보충.
    # 통합 거래대금 이력 = ka10081 _AL(장전·장후 포함 전체 세션) — 당일 순위 거래대금(NXT 장전 포함 누적)과 같은 범위.
    def detail!(stock, date, data_date, packet)
      krx = daily_bars(stock["ticker"], date, api: "ka11081")
      if data_date && krx.last.fetch("time") != data_date.iso8601
        today = daily_bars(stock["ticker"], date, api: "ka10081").find { |bar| bar["time"] == data_date.iso8601 }
        krx << today if today
      end
      combined = daily_bars("#{stock["ticker"]}_AL", date, api: "ka10081")
      data_date ||= krx.last.fetch("time")
      raise "판단일(#{data_date}) 일봉 없음" unless krx.last.fetch("time") == data_date.to_s

      values = combined.to_h { |bar| [ bar.fetch("time"), bar.fetch("value_eok") ] }
      today_value = packet[:preview] ? values[data_date.to_s] : stock["trade_value_eok"]
      stock["metrics"] = self.class.metrics(krx, values, today_value)
      stock["chart"] = krx.last(RULES[:chart_days]).map { |bar| bar.values_at("time", "open", "high", "low", "close").push(values[bar.fetch("time")]) }
    end

    def enrich_candidate!(stock, packet)
      data_date = Date.iso8601(stock.dig("metrics", "data_date"))
      flows = @client.investor_flows(stock["ticker"], data_date)
      stock["metrics"]["flows"] = self.class.flow_summary(flows, before: data_date)
      strength = @client.daily_execution_strength(stock["ticker"]).find { |row| row.fetch(:date) == data_date }
      stock["metrics"]["exec_strength"] = strength && self.class.round(strength.fetch(:execution_strength))
      stock["metrics"]["pm_value_share"] = afternoon_share(stock["ticker"], data_date)
    rescue StandardError => error
      packet[:errors] << "#{stock["ticker"]} 보조 자료: #{error.class}: #{error.message}".truncate(220)
    end

    # 14:30 이후 ~ 판단 시각까지 KRX 거래대금이 당일 누적에서 차지하는 비율(%)
    def afternoon_share(ticker, data_date)
      rows = @client.post("/api/dostk/chart", "ka10080", { stk_cd: ticker, tic_scope: "1", upd_stkpc_tp: "0", base_dt: data_date.strftime("%Y%m%d") })
                    .fetch("stk_min_pole_chart_qry", [])
      today = rows.select { |row| row.fetch("cntr_tm").start_with?(data_date.strftime("%Y%m%d")) }
      value = ->(row) { number(row["cur_prc"]).abs * number(row["trde_qty"]).abs }
      total = today.sum(&value)
      afternoon = today.select { |row| row.fetch("cntr_tm")[8, 4] > "1430" }.sum(&value)
      total.positive? ? self.class.round(afternoon / total * 100, 1) : nil
    end

    def daily_bars(code, date, api:)
      key = api == "ka11081" ? "result_list" : "stk_dt_pole_chart_qry"
      rows = @client.post("/api/dostk/chart", api, { stk_cd: code, base_dt: date.strftime("%Y%m%d"), upd_stkpc_tp: "1" }).fetch(key, [])
      bars = rows.map do |row|
        { "time" => Date.strptime(row.fetch("dt"), "%Y%m%d").iso8601, "open" => number(row["open_pric"]).abs, "high" => number(row["high_pric"]).abs,
          "low" => number(row["low_pric"]).abs, "close" => number(row["cur_prc"]).abs, "volume" => number(row["trde_qty"]).abs,
          "value_eok" => self.class.round(number(row["trde_prica"]).abs / 100.0, 1) }
      end
      bars = bars.select { |bar| bar["low"].positive? && bar["time"] <= date.iso8601 }.uniq { |bar| bar["time"] }.sort_by { |bar| bar["time"] }
      raise "#{code} 일봉 없음" if bars.empty?

      bars
    end

    def index_quotes
      INDEX.map do |market_code, index|
        data = @client.post("/api/dostk/sect", "ka20001", { mrkt_tp: index[:market], inds_cd: index[:code] })
        { market_code: market_code, code: index[:code], name: index[:name], price: number(data["cur_prc"]).abs,
          change_pct: number(data["flu_rt"]), received_at: Time.current.iso8601 }
      end
    end

    def masters_for(date)
      cache = ROOT.join("masters-#{date.iso8601}.json")
      return JSON.parse(cache.read) if cache.exist?

      masters = %w[0 10].flat_map { |market| @market_data.pages("ka10099", "/api/dostk/stkinfo", { mrkt_tp: market }, "list") }
                       .uniq { |row| row["code"] }.index_by { |row| row["code"] }
      write(cache, masters)
      masters
    end

    def warning_text(meta)
      parts = []
      parts << "투자유의(#{meta["orderWarning"]})" unless meta["orderWarning"].to_s == "0"
      parts << meta["state"].to_s.scan(/단기과열|투자경고|투자위험|투자주의/).uniq
      parts.flatten.join(" · ").presence
    end

    def check_window!(mode)
      start, finish = WINDOW.fetch(mode).map { |clock| Time.zone.parse("#{@now.to_date.iso8601} #{clock}") }
      return if @now >= start && @now <= finish

      raise "판정 허용 시각(#{WINDOW.fetch(mode).join("~")}) 밖입니다. 이후 시세로 판단 시점 자료를 대신 만들지 않습니다."
    end

    def number(value)
      value.to_s.delete(",").strip.to_f
    end

    def round(value, digits = 2)
      self.class.round(value, digits)
    end

    def write(path, data)
      temp = Pathname.new("#{path}.#{Process.pid}.tmp")
      temp.write(JSON.pretty_generate(data))
      File.rename(temp, path)
      path
    end
  end
end
