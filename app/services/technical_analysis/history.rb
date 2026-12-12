require "set"

module TechnicalAnalysis
  class History
    def initialize(client: Kiwoom::Client.new)
      @client = client
    end

    def fetch(ticker, date)
      raise ArgumentError, "KRX 종목코드가 아닙니다" unless ticker.match?(/\A[0-9A-Z]{6}\z/)

      rows = []
      next_key = ""
      seen_keys = Set.new
      # Keep base_dt fixed so every page shares the same adjustment basis.
      20.times do
        response = @client.post(
          "/api/dostk/chart", "ka11081",
          { stk_cd: ticker, base_dt: date.strftime("%Y%m%d"), upd_stkpc_tp: "1" },
          cont_yn: next_key.empty? ? "N" : "Y", next_key: next_key
        )
        page = response.fetch("result_list")
        raise "차트 응답이 배열이 아닙니다" unless page.is_a?(Array)

        rows.concat(page)
        oldest = page.map { |row| Date.strptime(row.fetch("dt"), "%Y%m%d") }.min
        headers = @client.last_response_headers
        break if oldest.nil? || oldest <= date - 6.years || headers["cont-yn"] != "Y"

        next_key = headers["next-key"].to_s
        raise "차트 연속조회 키가 없거나 반복되었습니다" if next_key.empty? || !seen_keys.add?(next_key)
        raise "과거 차트 조회 한도를 초과했습니다" if seen_keys.size == 20
      end

      rows.map { |row| normalize(row) }
          .select { |bar| bar.fetch("time") <= date.iso8601 }
          .uniq { |bar| bar.fetch("time") }.sort_by { |bar| bar.fetch("time") }
    end

    private

    def normalize(row)
      bar = { "time" => Date.strptime(row.fetch("dt"), "%Y%m%d").iso8601 }
      { "open" => "open_pric", "high" => "high_pric", "low" => "low_pric", "close" => "cur_prc", "volume" => "trde_qty" }.each do |name, key|
        value = row.fetch(key).to_s.delete(",").strip
        raise "잘못된 #{key} 값" unless value.match?(/\A[+-]?\d+(\.\d+)?\z/)

        bar[name] = value.to_f.abs
      end
      raise "잘못된 OHLC 범위" unless bar["low"].positive? && bar["low"] <= [ bar["open"], bar["close"] ].min && bar["high"] >= [ bar["open"], bar["close"] ].max

      bar
    end
  end
end
