# Register through Solid Queue's lifecycle hooks; no polling runs in web processes.
watchdog = nil
SolidQueue::Supervisor.on_start do |supervisor|
  watchdog = JobWorkerWatchdog.new(supervisor_id: supervisor.process_id, minimum_workers: ENV.fetch("EXPECTED_QUEUE_WORKERS", "5").to_i)
  watchdog.start
end
SolidQueue::Supervisor.on_stop { watchdog&.stop }
