class JournalWriter
  class Invalid < StandardError; end

  def self.write!(journal)
    journal.with_lock do
      yield
      entries = journal.journal_entries.reload.to_a
      if journal.strategy == "closing" && entries.count { |entry| entry.side == "buy" } > 1
        raise Invalid, "종가배팅은 매수 한 건만 기록합니다."
      end
      result = JournalAccounting.new(entries)
      raise Invalid, result.errors.join(" ") if result.errors.any?
      if journal.status == "completed" && result.status == "holding"
        other = TradingJournal.where(stock_id: journal.stock_id, strategy: journal.strategy, status: %w[draft holding]).where.not(id: journal.id).exists?
        raise Invalid, "같은 종목·유형의 진행 중 일지가 있어 다시 보유 상태로 변경할 수 없습니다." if other
      end
      journal.update!(status: result.status)
    end
  rescue ActiveRecord::RecordNotUnique
    raise Invalid, "같은 종목·유형의 진행 중 일지가 이미 있습니다."
  end
end
