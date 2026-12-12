module CollectionAutomation
  class Supervisor
    def initialize(now: Time.current)
      @now = now
    end

    def tick
      calendar = TechnicalAnalysis::Calendar.new
      following = @now.to_date + 1
      following += 1 until calendar.session?(following)
      [ @now.to_date, following ].each do |date|
        %w[intraday closing].each { |kind| Schedule.plan!(date, kind) }
      end
      MarketSnapshot.where(automation_version: 1).where.not(status: %w[success skipped missed]).find_each { |snapshot| reconcile(snapshot) }
    end

    private

    def reconcile(snapshot)
      snapshot.with_lock do
        return if snapshot.lease_expires_at && snapshot.lease_expires_at > @now
        calendar = TechnicalAnalysis::Calendar.new
        if calendar.known?(snapshot.trade_date) && !calendar.session?(snapshot.trade_date)
          snapshot.update!(status: "skipped", completed_at: @now, failure_message: "KRX 비거래일")
          return
        end
        unless snapshot.core_received_at
          if @now >= snapshot.capture_deadline || snapshot.trade_date < @now.to_date
            snapshot.update!(status: "missed", failed_at: @now, lease_token: nil, lease_expires_at: nil,
              failure_message: "허용 시각에 핵심 자료를 확보하지 못했습니다. 이후 시세로 대체하지 않습니다.")
            return
          end
        end
        if snapshot.core_received_at && @now >= snapshot.enrichment_deadline
          snapshot.update!(status: "partial", next_retry_at: nil, lease_token: nil, lease_expires_at: nil,
            failure_message: "보완 기한 종료 · 누락 항목 확인 필요")
          return
        end
        unless snapshot.core_received_at || snapshot.core_enqueued_at
          PrepareMarketSnapshotJob.set(wait_until: [ snapshot.scheduled_at - 5.minutes, @now ].max).perform_later(snapshot.id)
          CollectMarketSnapshotJob.set(wait_until: [ snapshot.scheduled_at, @now ].max).perform_later(snapshot.snapshot_type, snapshot.trade_date.iso8601)
          snapshot.update!(core_enqueued_at: @now, next_retry_at: [ snapshot.scheduled_at + 15.seconds, @now + 15.seconds ].max)
          return
        end
        return if snapshot.next_retry_at && snapshot.next_retry_at > @now
        return if @now < snapshot.scheduled_at - 5.minutes

        if snapshot.core_received_at
          EnrichMarketSnapshotJob.perform_later(snapshot.id)
        elsif @now >= snapshot.scheduled_at
          CollectMarketSnapshotJob.perform_later(snapshot.snapshot_type, snapshot.trade_date.iso8601)
        elsif snapshot.prepared_at.nil?
          PrepareMarketSnapshotJob.perform_later(snapshot.id)
        else
          return
        end
        snapshot.update!(next_retry_at: @now + 30.seconds)
      end
    end
  end
end
