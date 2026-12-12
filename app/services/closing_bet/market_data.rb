require "json"
require "fileutils"

module ClosingBet
  class MarketData
    ROOT = Rails.root.join("storage", "closing_bet")
    BAD_STATE = /관리|거래정지|정리매매|투자경고|투자위험|단기과열/

    def initialize(client: Kiwoom::Client.new(request_delay: 0.35, priority: :critical), now: Time.current)
      @client, @now = client, now
    end

    def pages(api, endpoint, body, key, limit: 30)
      rows, cursor, seen = [], "", []
      limit.times do
        response = @client.post(endpoint, api, body, cont_yn: cursor.empty? ? "N" : "Y", next_key: cursor)
        rows.concat(response.fetch(key))
        return rows if block_given? && yield(rows)
        headers = @client.last_response_headers
        return rows unless headers["cont-yn"] == "Y"
        cursor = headers["next-key"].to_s
        raise "연속조회 키 누락/반복: #{api}" if cursor.empty? || seen.include?(cursor)
        seen << cursor
      end
      raise "연속조회 한도 초과: #{api}"
    end

    def trading_dates(date)
      pages("ka20006", "/api/dostk/chart", { inds_cd: "001", base_dt: date.strftime("%Y%m%d") }, "inds_dt_pole_qry") { |r| r.size >= 20 }
        .map { |r| Date.strptime(r.fetch("dt"), "%Y%m%d") }.uniq.select { |d| d <= date }.sort
    end

    def minute_bars(ticker, date, earliest)
      body = { stk_cd: ticker, tic_scope: "1", upd_stkpc_tp: "0", base_dt: date.strftime("%Y%m%d") }
      pages("ka10080", "/api/dostk/chart", body, "stk_min_pole_chart_qry", limit: 10) do |rows|
        rows.any? { |row| row.fetch("cntr_tm")[0, 8] < earliest.strftime("%Y%m%d") }
      end
    end

    def self.eligible?(row)
      return false unless %w[0 10].include?(row["marketCode"])
      return false unless %w[0].include?(row["orderWarning"])
      return false if row["auditInfo"].to_s.empty? || row["auditInfo"].to_s.match?(BAD_STATE) || row["state"].to_s.match?(BAD_STATE)
      return false if row["upSizeName"].to_s.empty?
      !row["name"].to_s.match?(/스팩|SPAC|우$|우[BC]$|우선주/i)
    end

    def capture!(mode: "initial", preview: false, limit: 100)
      raise "알 수 없는 모드" unless %w[initial review].include?(mode)
      date = @now.to_date
      stamp = date.iso8601
      directory = ROOT.join(preview ? "preview-#{stamp}" : stamp)
      FileUtils.mkdir_p(directory)
      File.open(ROOT.join("capture.lock"), "w") do |lock|
        raise "다른 수집 작업 실행 중" unless lock.flock(File::LOCK_EX | File::LOCK_NB)
        path = directory.join("#{mode}.json")
        return path if path.exist? && !preview
        cutoff = @now.change(hour: 14, min: mode == "initial" ? 30 : 0, sec: 0)
        cutoff = @now if preview
        if !preview && mode == "initial" && !(@now >= cutoff && @now <= cutoff + 60.seconds)
          raise "14:30~14:31 순위 수집 창을 놓쳤습니다. 현재 순위로 과거 보고서를 대체하지 않습니다."
        end
        raise "기준 시각 전 실행" if @now < cutoff
        packet = { version: "closing-bet-v1", mode: mode, preview: preview, trade_date: stamp,
                   cutoff: cutoff.iso8601, started_at: @now.iso8601, status: "collecting", errors: [] }
        # Rank is captured first; later chart retrieval is clipped to cutoff by the report engine.
        if mode == "initial"
          packet[:ranking] = pages("ka10032", "/api/dostk/rkinfo", { mrkt_tp: "000", mang_stk_incls: "0", stex_tp: "3" }, "trde_prica_upper") { |r| r.size >= 1000 }
          packet[:ranking_received_at] = Time.current.iso8601
          packet[:market_quotes] = [ [ "0", "001" ], [ "1", "101" ] ].map do |market, code|
            quote = @client.post("/api/dostk/sect", "ka20001", { mrkt_tp: market, inds_cd: code })
            { code: code, data: quote, received_at: Time.current.iso8601 }
          end
        end
        dates = trading_dates(date)
        unless dates.include?(date)
          packet[:status] = "holiday"
          return write(path, packet)
        end
        packet[:trading_dates] = dates.map(&:iso8601)
        if mode == "initial"
          masters = %w[0 10].flat_map { |market| pages("ka10099", "/api/dostk/stkinfo", { mrkt_tp: market }, "list") }.uniq { |r| r["code"] }.index_by { |r| r["code"] }
          eligible = packet[:ranking].filter_map do |rank|
            ticker = rank.fetch("stk_cd").delete_prefix("A").split("_").first
            meta = masters[ticker]
            next unless meta && self.class.eligible?(meta)
            { ticker: ticker, rank: rank, meta: meta }
          end.uniq { |r| r[:ticker] }.first(limit)
          packet[:universe] = eligible
          packet[:master_received_at] = Time.current.iso8601
        else
          previous = dates[-2]
          packet[:report_date] = previous.iso8601
          manifest = ROOT.join(previous.iso8601, "published.json")
          unless manifest.exist?
            packet[:status] = "no_previous_report"
            return write(path, packet)
          end
          packet[:universe] = JSON.parse(manifest.read).fetch("candidates").map { |r| { ticker: r.fetch("ticker"), meta: r.fetch("meta"), rank: r.fetch("rank") } }
        end
        write(directory.join("#{mode}-pending.json"), packet)
        packet[:stocks] = packet[:universe].map do |stock|
          stock.merge(bars: minute_bars(stock[:ticker], date, dates[-(mode == "initial" ? 3 : 4)]), received_at: Time.current.iso8601)
        rescue StandardError => e
          packet[:errors] << "#{stock[:ticker]}: #{e.class}: #{e.message}"
          stock.merge(bars: [], error: e.message)
        end
        packet[:indices] = %w[001 101].map do |code|
          bars = pages("ka20005", "/api/dostk/chart", { inds_cd: code, tic_scope: "1", base_dt: date.strftime("%Y%m%d") }, "inds_min_pole_qry", limit: 10) { |r| r.any? { |v| v["cntr_tm"][0, 8] < dates[-3].strftime("%Y%m%d") } }
          { code: code, bars: bars }
        end
        packet[:us_indices] = collect_us(cutoff, packet[:errors]) if mode == "initial"
        packet[:status] = packet[:errors].empty? ? "ready" : "partial"
        packet[:completed_at] = Time.current.iso8601
        write(path, packet)
      end
    rescue StandardError => e
      write(directory.join("#{mode}-error.json"), { at: Time.current.iso8601, error: "#{e.class}: #{e.message}" }) if directory
      raise
    end

    def collect_us(cutoff, errors)
      client = GlobalAssets::YahooChartClient.new
      [ [ "S&P500", "^GSPC" ], [ "나스닥", "^IXIC" ] ].filter_map do |name, symbol|
        # Reuse the existing HTTP client, retain raw timestamps for later cutoff validation.
        { name: name, symbol: symbol, received_at: Time.current.iso8601, data: client.quote(symbol).fetch(:raw_payload) }
      rescue StandardError => e
        errors << "#{name}: #{e.message}"
        nil
      end
    end

    def write(path, data)
      temp = Pathname.new("#{path}.#{Process.pid}.tmp")
      temp.write(JSON.pretty_generate(data))
      File.rename(temp, path)
      path
    end
  end
end
