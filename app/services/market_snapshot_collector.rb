class MarketSnapshotCollector
  MIN_TRADE_VALUE = 100_000_000_000
  MIN_CHANGE_RATE = 10
  class CollectionError < StandardError; end

  def initialize(client: Kiwoom::Client.new)
    @client = client
  end

  def collect!(trade_date:, snapshot_type:, core_only: false)
    snapshot = CollectionAutomation::Schedule.plan!(trade_date, snapshot_type)
    return snapshot if snapshot.successful_data? && snapshot.automation_version.zero?
    return snapshot if snapshot.status.in?(%w[success missed skipped])

    lease = CollectionAutomation::Lease.new(snapshot)
    return snapshot unless lease.acquire
    begin
      capture(snapshot, lease) unless snapshot.core_received_at
    rescue CollectionAutomation::Lease::Lost
      return snapshot.reload
    rescue StandardError => error
      record_failure(snapshot, lease, error)
      raise
    ensure
      lease.release
    end
    enrich!(snapshot) if !core_only && snapshot.reload.core_received_at
    snapshot.reload
  end

  def prepare!(snapshot)
    return if snapshot.prepared_at || snapshot.core_received_at || Time.current >= snapshot.capture_deadline
    lease = CollectionAutomation::Lease.new(snapshot)
    return unless lease.acquire
    begin
      verify_session!(snapshot)
      lease.commit { snapshot.update!(prepared_at: Time.current, failure_message: nil) }
    rescue CollectionAutomation::Lease::Lost
      nil
    rescue StandardError => error
      record_failure(snapshot, lease, error)
    ensure
      lease.release
    end
  end

  def enrich!(snapshot)
    return snapshot unless snapshot.core_received_at && !snapshot.status.in?(%w[success skipped missed])
    lease = CollectionAutomation::Lease.new(snapshot)
    return snapshot unless lease.acquire
    begin
      snapshot.snapshot_items.where.not(metrics_state: "complete").find_each do |item|
        break if Time.current >= snapshot.enrichment_deadline
        next if item.metrics_retry_at && item.metrics_retry_at > Time.current
        begin
          metrics = collect_metrics(item.stock.ticker, snapshot)
          lease.commit do
            metrics.each do |metric|
              item.daily_metrics.find_or_initialize_by(metric_date: metric.delete(:metric_date)).update!(metric)
            end
            item.update!(metrics_state: "complete", metrics_observed_at: Time.current, metrics_error: nil,
              metrics_retry_at: nil, metrics_attempts: item.metrics_attempts + 1)
          end
        rescue CollectionAutomation::Lease::Lost
          raise
        rescue StandardError => error
          lease.commit do
            attempts = item.metrics_attempts + 1
            item.update!(metrics_state: "pending", metrics_error: error.message.truncate(160), metrics_attempts: attempts,
              metrics_retry_at: Time.current + [ 30 * (2**[ attempts, 6 ].min), 600 ].min.seconds)
          end
        end
      end
      lease.commit do
        missing = snapshot.snapshot_items.where.not(metrics_state: "complete").count
        expired = Time.current >= snapshot.enrichment_deadline
        snapshot.update!(status: missing.zero? ? "success" : (expired ? "partial" : "enriching"),
          completed_at: missing.zero? ? Time.current : nil, next_retry_at: missing.zero? || expired ? nil : 1.minute.from_now,
          failure_message: missing.zero? ? nil : "지표 #{missing}종목 보완 #{expired ? '기한 종료' : '대기'}")
      end
    rescue CollectionAutomation::Lease::Lost
      nil
    ensure
      lease.release
    end
    snapshot.reload
  end

  private

  def capture(snapshot, lease)
    now = Time.current
    return if now < snapshot.scheduled_at
    if now >= snapshot.capture_deadline || snapshot.trade_date != now.to_date
      lease.commit { snapshot.update!(status: "missed", failed_at: now, failure_message: "핵심 수집 허용 시각 경과 · 과거 시세 대체 금지") }
      return
    end
    lease.commit { snapshot.update!(status: "collecting") }
    verify_session!(snapshot) unless snapshot.prepared_at
    requested = Time.current
    candidates = @client.top_volume_candidates.first(100)
    received = Time.current
    raise CollectionError, "허용 시각 이후에 응답이 도착했습니다" unless received < snapshot.capture_deadline && received.to_date == snapshot.trade_date
    source_time = nil
    if @client.respond_to?(:last_response_headers)
      source_time = Time.httpdate(@client.last_response_headers.fetch("date")).in_time_zone
      unless source_time >= snapshot.scheduled_at && source_time < snapshot.capture_deadline && (received - source_time).abs <= 30
        raise CollectionError, "제공처 시각과 수집 시각이 일치하지 않습니다"
      end
    end
    raise CollectionError, "순위 자료가 비어 있습니다" if candidates.empty?
    selected = candidates.select { |item| item.fetch(:trade_value) >= MIN_TRADE_VALUE || item.fetch(:change_rate) >= MIN_CHANGE_RATE }
    raise CollectionError, "수집 조건에 맞는 종목이 없습니다" if selected.empty?
    raise CollectionError, "순위에 중복 종목이 포함되어 있습니다" unless selected.map { |item| item[:ticker] }.uniq.size == selected.size
    selected.each do |item|
      raise CollectionError, "유효하지 않은 가격 자료" unless item[:ticker].to_s.match?(/\A[0-9A-Z]{6}\z/) && item[:name].present? && item[:current_price].to_i.positive? && item[:volume].to_i >= 0 && item[:trade_value].to_i >= 0 && item[:change_rate].to_d.finite?
    end
    lease.commit do
      selected.each do |item|
        stock = Stock.find_or_initialize_by(ticker: item.fetch(:ticker))
        stock.update!(name: item.fetch(:name), market: item[:market])
        snapshot.snapshot_items.find_or_initialize_by(stock: stock).update!(item.slice(:trade_value, :volume, :current_price, :change_rate, :raw_payload))
      end
      snapshot.update!(core_requested_at: requested, core_received_at: received, core_payload: candidates.as_json,
        status: "enriching", attempts: snapshot.attempts + 1, failure_message: nil, next_retry_at: nil)
      snapshot.collection_logs.create!(stage: "core", level: "info", message: "시점 자료 확보",
        occurred_at: received, details: { selected_count: selected.size, requested_at: requested, received_at: received, source_http_at: source_time })
    end
  end

  def verify_session!(snapshot)
    calendar = TechnicalAnalysis::Calendar.new
    raise CollectionError, "KRX 비거래일" if calendar.known?(snapshot.trade_date) && !calendar.session?(snapshot.trade_date)
    raise CollectionError, "당일 KRX 시세 확인 대기" unless @client.trading_day?(snapshot.trade_date)
  end

  def collect_metrics(ticker, snapshot)
    investors = @client.investor_flows(ticker, snapshot.trade_date).index_by { |row| row.fetch(:date) }
    strengths = @client.daily_execution_strength(ticker).index_by { |row| row.fetch(:date) }
    # Later same-day observations cannot be represented as 14:30 observations.
    include_today = snapshot.snapshot_type == "closing" || Time.current < snapshot.capture_deadline
    dates = strengths.keys.select { |date| include_today ? date <= snapshot.trade_date : date < snapshot.trade_date }.sort.reverse.first(10)
    raise CollectionError, "확인 가능한 10일 지표 부족" if dates.size < 10
    dates.map do |date|
      investor = investors.fetch(date) { raise CollectionError, "#{date} 수급 자료 누락" }
      strength = strengths.fetch(date)
      { metric_date: date, institution_net_purchase: investor.fetch(:institution), pension_net_purchase: investor.fetch(:pension),
        foreign_net_purchase: investor.fetch(:foreign), individual_net_purchase: investor.fetch(:individual),
        execution_strength: strength.fetch(:execution_strength), raw_investor_payload: investor.fetch(:raw_payload), raw_strength_payload: strength.fetch(:raw_payload) }
    end
  end

  def record_failure(snapshot, lease, error)
    lease.commit do
      attempts = snapshot.attempts + 1
      expired = Time.current >= snapshot.capture_deadline
      snapshot.update!(attempts: attempts, status: expired ? "missed" : "failed", failed_at: Time.current,
        failure_message: error.message.truncate(160), next_retry_at: Time.current + [ 2**[ attempts, 5 ].min, 30 ].min.seconds)
      snapshot.collection_logs.create!(stage: "capture", level: "error", message: error.message.truncate(300),
        occurred_at: Time.current, details: { class: error.class.name })
    end
  rescue CollectionAutomation::Lease::Lost
    nil
  end
end
