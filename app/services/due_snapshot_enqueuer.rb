class DueSnapshotEnqueuer
  def initialize(now: Time.current)
    @now = now
  end

  def enqueue_due!
    CollectionAutomation::Supervisor.new(now: @now).tick
  end
end
