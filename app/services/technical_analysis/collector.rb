module TechnicalAnalysis
  class Collector
    LOCK_ID = 62_910_081

    def initialize(client: Kiwoom::Client.new, calendar: Calendar.new)
      @client = client
      @calendar = calendar
    end

    def collect!(date:, force: false)
      raise ArgumentError, "마감 후 수집 시각이 되지 않은 거래일입니다" if date > @calendar.latest_due_date

      TechnicalChartRun.connection_pool.with_connection do |connection|
        locked = connection.select_value("SELECT pg_try_advisory_lock(#{LOCK_ID})")
        return unless locked

        begin
          collect_locked(date, force: force)
        ensure
          connection.execute("SELECT pg_advisory_unlock(#{LOCK_ID})")
        end
      end
    end

    private

    def collect_locked(date, force:)
      run = TechnicalChartRun.find_or_create_by!(trade_date: date)
      stock_ids = SnapshotItem.joins(:market_snapshot).merge(MarketSnapshot.where(status: %w[success enriching partial])).distinct.pluck(:stock_id)
      complete = run.status == "success" && run.total_count == stock_ids.size && TechnicalChartDataset.where(stock_id: stock_ids).count == stock_ids.size
      return run if !force && (complete || run.status == "closed" || (run.attempts.positive? && Time.current >= CollectionAutomation::Schedule.deadline(date)))

      run.update!(status: "running", started_at: Time.current, completed_at: nil, error_message: nil, attempts: run.attempts + 1)
      history = History.new(client: @client)
      market = history.fetch("005930", date)
      unless market.last&.fetch("time") == date.iso8601
        raise "기준 종목의 당일 정규장 시세가 아직 제공되지 않았습니다" if @calendar.known?(date) && @calendar.session?(date)

        run.update!(status: "closed", completed_at: Time.current)
        return run
      end

      run.update!(total_count: stock_ids.size, success_count: 0, failure_count: 0)
      Stock.where(id: stock_ids).find_each do |stock|
        dataset = TechnicalChartDataset.find_or_create_by!(stock: stock)
        if dataset.trade_date && dataset.trade_date >= date && dataset.error_message.blank? && !force
          run.increment!(:success_count)
          next
        end

        begin
          bars = stock.ticker == "005930" ? market : fetch_with_retry(history, stock.ticker, date)
          raise "조회 가능한 시세가 없습니다" if bars.empty?

          data = DatasetBuilder.new(calendar: @calendar).build(bars, as_of: date)
          dataset.update!(**data, trade_date: Date.iso8601(bars.last.fetch("time")), captured_at: Time.current, attempted_at: Time.current, error_message: nil)
          run.increment!(:success_count)
        rescue StandardError => error
          dataset.update!(attempted_at: Time.current, error_message: error.message.truncate(300))
          run.increment!(:failure_count)
          Rails.logger.warn("주봉 시세 수집 실패 #{stock.ticker}: #{error.class}")
        end
      end
      run.update!(status: run.failure_count.zero? ? "success" : "partial", completed_at: Time.current)
      run
    rescue StandardError => error
      run&.update!(status: "failed", completed_at: Time.current, error_message: error.message.truncate(300))
      raise
    end

    def fetch_with_retry(history, ticker, date)
      attempts = 0
      begin
        attempts += 1
        history.fetch(ticker, date)
      rescue Kiwoom::ApiError, Net::ReadTimeout, Net::OpenTimeout
        raise if attempts >= 3

        sleep(attempts)
        retry
      end
    end
  end
end
