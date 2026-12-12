module TradingJournalsHelper
  def journal_status_label(status)
    { "draft" => "검토 중", "holding" => "보유 중", "completed" => "매매 완료" }.fetch(status)
  end

  def journal_money(value)
    number_with_precision(value, precision: 2, strip_insignificant_zeros: true, delimiter: ",")
  end

  def journal_entry_label(entry)
    return "매도" if entry.side == "sell"

    first = entry.trading_journal.journal_entries.where(side: "buy").order(:trade_date, :position, :id).first
    first&.id == entry.id ? "매수" : "추가매수"
  end
end
