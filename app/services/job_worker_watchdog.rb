class JobWorkerWatchdog
  STARTUP_GRACE = 180
  CHECK_INTERVAL = 30
  HEARTBEAT_MAX_AGE = 2.minutes
  MISSED_CHECK_LIMIT = 3

  def initialize(supervisor_id:, minimum_workers: 1, terminate: -> { Process.kill("TERM", Process.pid) })
    @supervisor_id = supervisor_id
    @minimum_workers = minimum_workers
    @terminate = terminate
    @missed_checks = 0
  end

  def start
    @thread = Thread.new do
      Thread.current.name = "job-worker-watchdog"
      sleep STARTUP_GRACE
      loop do
        Rails.application.executor.wrap { check }
        sleep CHECK_INTERVAL
      end
    end
  end

  def stop
    @thread&.kill
  end

  def check(now: Time.current)
    healthy = SolidQueue::Process.where(supervisor_id: @supervisor_id, kind: "Worker")
      .where("last_heartbeat_at >= ?", now - HEARTBEAT_MAX_AGE).count >= @minimum_workers
    @missed_checks = healthy ? 0 : @missed_checks + 1
    return unless @missed_checks >= MISSED_CHECK_LIMIT

    Rails.logger.error("수집 작업자 heartbeat 중단: supervisor #{@supervisor_id}; 작업 서비스를 재시작합니다")
    @terminate.call
  rescue ActiveRecord::ActiveRecordError => error
    # A temporary database outage must not be mistaken for a missing worker.
    @missed_checks = 0
    Rails.logger.warn("수집 작업자 상태 확인 실패: #{error.class.name}")
  end
end
