module CollectionAutomation
  module Schedule
    module_function

    def at(date, hour, minute = 0)
      Time.zone.local(date.year, date.month, date.day, hour, minute)
    end

    def deadline(date)
      calendar = TechnicalAnalysis::Calendar.new
      following = date + 1
      following += 1 until calendar.session?(following)
      at(following, 9)
    end

    def plan!(date, kind)
      snapshot = MarketSnapshot.find_or_create_by!(trade_date: date, snapshot_type: kind)
      snapshot.with_lock do
        return snapshot if snapshot.automation_version == 1 || snapshot.successful_data?

        starts = kind == "intraday" ? at(date, 14, 30) : at(date, 16)
        snapshot.update!(automation_version: 1, scheduled_at: starts,
          capture_deadline: kind == "intraday" ? starts + 1.minute : at(date, 20),
          enrichment_deadline: deadline(date), status: "pending", failure_message: nil)
      end
      snapshot
    end
  end
end
