# Run by the independent Mac supervisor, never through the queue being checked.
require "socket"
CollectionAutomation::Supervisor.new.tick
processes = SolidQueue::Process.where(hostname: Socket.gethostname).where("last_heartbeat_at > ?", 2.minutes.ago)
workers = processes.where(kind: "Worker").count
healthy = workers >= ENV.fetch("EXPECTED_QUEUE_WORKERS", "5").to_i && processes.where(kind: "Scheduler").exists? && processes.where(kind: "Dispatcher").exists?
report = { observed_at: Time.current.iso8601, status: healthy ? "healthy" : "unhealthy", workers: workers,
  ready: SolidQueue::ReadyExecution.count, claimed: SolidQueue::ClaimedExecution.count }
path = Rails.root.join("tmp", "collection-health.json")
temporary = path.sub_ext(".new")
File.write(temporary, JSON.generate(report))
File.rename(temporary, path)
puts report.to_json
exit(healthy ? 0 : 42)
