class JournalEntriesController < ApplicationController
  def create
    journal = TradingJournal.find(params[:trading_journal_id])
    side = params[:side]
    raise JournalWriter::Invalid, "매수 또는 매도를 선택해 주세요." unless side.in?(%w[buy sell])
    raise JournalWriter::Invalid, "매매 완료 일지에는 거래를 추가할 수 없습니다. 새 일지를 작성해 주세요." if journal.status == "completed"
    raise JournalWriter::Invalid, "매도할 잔량이 없습니다." if side == "sell" && journal.status != "draft" && journal.accounting.remaining.zero?

    JournalWriter.write!(journal) do
      @entry = journal.journal_entries.create!(side: side, trade_date: Date.current, position: journal.journal_entries.maximum(:position).to_i + 1)
    end
    JournalCharts.request!(@entry)
    redirect_to trading_journal_path(journal, anchor: "entry-#{@entry.id}"), notice: "입력 영역을 추가했습니다."
  rescue JournalWriter::Invalid, ActiveRecord::RecordInvalid => error
    redirect_to trading_journal_path(journal), alert: error.message
  end

  def update
    entry = JournalEntry.find(params[:id])
    journal = entry.trading_journal
    if journal.status == "completed" && !entry.executed? && params.dig(:journal_entry, :price).present?
      raise JournalWriter::Invalid, "전량 매도 후 새 거래는 새 일지에 작성해 주세요."
    end
    files = Array(params.dig(:journal_entry, :images)).reject(&:blank?)
    files.each do |file|
      raise JournalWriter::Invalid, "10MB 이하의 PNG/JPEG/WebP 이미지를 첨부해 주세요." if file.size > 10.megabytes || !Marcel::MimeType.for(file.tempfile).in?(%w[image/png image/jpeg image/webp])
    end
    JournalWriter.write!(journal) do
      attrs = params.require(:journal_entry).permit(:trade_date, :trade_time, :price, :quantity, :reason, :feedback, :lock_version)
      entry.assign_attributes(attrs)
      entry.checklist = checklist_params(journal) if entry.side == "buy"
      reposition_for_time(entry) if entry.will_save_change_to_trade_time? || entry.will_save_change_to_trade_date?
      entry.images.attach(files) if files.any?
      entry.save!
    end
    JournalCharts.request!(entry)
    redirect_to trading_journal_path(journal, anchor: "entry-#{entry.id}"), notice: "저장했습니다."
  rescue JournalWriter::Invalid, ActiveRecord::RecordInvalid, ActiveRecord::StaleObjectError => error
    redirect_to trading_journal_path(journal, anchor: "entry-#{entry.id}"), alert: "저장하지 못했습니다: #{error.message}"
  end

  def destroy
    entry = JournalEntry.find(params[:id])
    journal = entry.trading_journal
    JournalWriter.write!(journal) { entry.destroy! }
    redirect_to trading_journal_path(journal), notice: "거래 입력을 삭제했습니다."
  rescue JournalWriter::Invalid => error
    redirect_to trading_journal_path(journal), alert: error.message
  end

  def move
    entry = JournalEntry.find(params[:id])
    journal = entry.trading_journal
    JournalWriter.write!(journal) do
      day = journal.ordered_entries.where(trade_date: entry.trade_date).to_a
      index = day.index { |row| row.id == entry.id }
      target = index + (params[:direction] == "up" ? -1 : 1)
      if target.between?(0, day.size - 1)
        day[index], day[target] = day[target], day[index]
        day.each_with_index { |row, i| row.update!(position: i + 1) }
      end
    end
    redirect_to trading_journal_path(journal), notice: "같은 날짜의 거래 순서를 변경했습니다."
  rescue JournalWriter::Invalid => error
    redirect_to trading_journal_path(journal), alert: error.message
  end

  private

  def checklist_params(journal)
    allowed = TradingJournal::CHECKLISTS.fetch(journal.strategy).each_index.map(&:to_s)
    raw = params[:checklist]&.to_unsafe_h || {}
    allowed.to_h do |key|
      item = raw.fetch(key, {})
      [ key, { "checked" => item["checked"] == "1", "note" => item["note"].to_s } ]
    end
  end

  def reposition_for_time(entry)
    others = entry.trading_journal.ordered_entries.where(trade_date: entry.trade_date).where.not(id: entry.id).to_a
    index = entry.trade_time.present? ? others.index { |row| row.trade_time.blank? || row.trade_time > entry.trade_time } : nil
    others.insert(index || others.size, entry)
    others.each_with_index do |row, i|
      row.position = i + 1
      row.save! unless row.id == entry.id
    end
  end
end
