module TechnicalAnalysis
  class Calendar
    def initialize(config: YAML.load_file(Rails.root.join("config/krx_calendar.yml")))
      @config = config.deep_stringify_keys
    end

    def known?(date)
      @config.fetch("years").include?(date.year)
    end

    def session?(date)
      !date.saturday? && !date.sunday? && !@config.fetch("closed_dates").include?(date.iso8601)
    end

    def collection_time(date)
      clock = @config.fetch("close_times", {}).fetch(date.iso8601, "15:30")
      hour, minute = clock.split(":").map(&:to_i)
      Time.zone.local(date.year, date.month, date.day, hour, minute) + 30.minutes
    end

    def latest_due_date(now = Time.current)
      date = now.to_date
      date -= 1 if now < collection_time(date)
      date -= 1 until session?(date)
      date
    end

    def confirmed_week?(week_start, as_of)
      return true if week_start.end_of_week < as_of.beginning_of_week
      return false unless known?(as_of)

      last_session = (week_start..week_start.end_of_week).select { |date| session?(date) }.last
      last_session.present? && as_of >= last_session
    end
  end
end
