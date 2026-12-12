require "test_helper"

class JobWorkerWatchdogTest < ActiveSupport::TestCase
  setup do
    @supervisor = SolidQueue::Process.register(kind: "Supervisor", name: SecureRandom.uuid, pid: 12345, hostname: "watchdog-test")
    @restarts = 0
    @watchdog = JobWorkerWatchdog.new(supervisor_id: @supervisor.id, terminate: -> { @restarts += 1 })
    @now = Time.current
  end

  teardown do
    SolidQueue::Process.where(supervisor_id: @supervisor.id).destroy_all
    @supervisor.destroy!
  end

  test "restarts when a living container has no registered worker for repeated checks" do
    2.times { @watchdog.check(now: @now) }
    assert_equal 0, @restarts
    @watchdog.check(now: @now)
    assert_equal 1, @restarts
  end

  test "healthy worker resets missed checks" do
    2.times { @watchdog.check(now: @now) }
    worker = register_worker
    @watchdog.check(now: @now)
    assert_equal 0, @restarts
    worker.destroy!
    2.times { @watchdog.check(now: @now) }
    assert_equal 0, @restarts
  end

  test "stale heartbeat causes recovery even if a worker record exists" do
    register_worker.update!(last_heartbeat_at: @now - 3.minutes)
    3.times { @watchdog.check(now: @now) }
    assert_equal 1, @restarts
  end

  private

  def register_worker
    SolidQueue::Process.register(kind: "Worker", name: SecureRandom.uuid, pid: 12346,
      hostname: "watchdog-test", supervisor: @supervisor)
  end
end
