module CollectionAutomation
  class Lease
    class Lost < StandardError; end

    def initialize(snapshot)
      @snapshot = snapshot
      @token = SecureRandom.uuid
    end

    def acquire
      @snapshot.with_lock do
        return false if @snapshot.lease_expires_at && @snapshot.lease_expires_at > Time.current
        @snapshot.update!(lease_token: @token, lease_expires_at: 90.seconds.from_now, last_progress_at: Time.current)
      end
      true
    end

    def commit
      @snapshot.with_lock do
        raise Lost unless @snapshot.lease_token == @token && @snapshot.lease_expires_at > Time.current
        yield
        @snapshot.update!(last_progress_at: Time.current, lease_expires_at: 90.seconds.from_now)
      end
    end

    def release
      @snapshot.with_lock do
        @snapshot.update!(lease_token: nil, lease_expires_at: nil) if @snapshot.lease_token == @token
      end
    end
  end
end
