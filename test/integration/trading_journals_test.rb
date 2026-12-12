require "test_helper"

class TradingJournalsTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    @old_adapter = ActiveJob::Base.queue_adapter
    ActiveJob::Base.queue_adapter = :test
    post session_path, params: { username: "admin", password: "change-me" }
    @stock = Stock.create!(ticker: "0017J0", name: "일지검증종목")
  end

  teardown do
    ActiveJob::Base.queue_adapter = @old_adapter
  end

  test "pick creates a draft and reuses active journal but separates strategies" do
    assert_difference "TradingJournal.count", 1 do
      post trading_journals_path, params: { stock_id: @stock.id, strategy: "closing" }
    end
    journal = TradingJournal.last
    assert_equal "draft", journal.status
    assert_equal "buy", journal.journal_entries.first.side
    assert_enqueued_jobs 1, only: CaptureJournalChartsJob
    assert_no_difference "TradingJournal.count" do
      post trading_journals_path, params: { stock_id: @stock.id, strategy: "closing" }
    end
    assert_redirected_to trading_journal_path(journal)
    post trading_journals_path, params: { stock_id: @stock.id, strategy: "swing" }
    assert_equal 2, @stock.trading_journals.count
    get trading_journal_path(journal)
    assert_response :success
    assert_select ".journal-check-row", count: 8
    assert_select ".journal-first-sale .journal-plus"
  end

  test "swing supports purchases sales checklist feedback and rejects overselling" do
    journal = new_journal
    buy = journal.journal_entries.first
    patch journal_entry_path(buy), params: { journal_entry: { price: 100, quantity: 10 }, checklist: { "0" => { checked: "1", note: "20주선 확인" } } }
    assert_equal "holding", journal.reload.status
    assert buy.reload.checklist["0"]["checked"]
    assert_equal "20주선 확인", buy.checklist["0"]["note"]
    post trading_journal_journal_entries_path(journal), params: { side: "sell" }
    sale = journal.journal_entries.order(:id).last
    patch journal_entry_path(sale), params: { journal_entry: { price: 120, quantity: 11 } }
    assert_nil sale.reload.quantity
    assert_equal 10, journal.accounting.remaining
    patch journal_entry_path(sale), params: { journal_entry: { price: 120, quantity: 4, reason: "일부 수익 실현", feedback: "기준 준수" } }
    assert_equal 6, journal.accounting.remaining
    assert_equal 80, journal.accounting.realized_profit
    assert_equal "기준 준수", sale.reload.feedback
    delete journal_entry_path(buy)
    assert JournalEntry.exists?(buy.id), "cannot remove the purchase covering a later sale"
    post trading_journal_journal_entries_path(journal), params: { side: "buy" }
    additional = journal.journal_entries.order(:id).last
    patch journal_entry_path(additional), params: { journal_entry: { price: 200, quantity: 6 } }
    assert_equal 12, journal.accounting.remaining
    assert_equal 150, journal.accounting.average_price
    get trading_journal_path(journal)
    assert_response :success
    assert_select ".journal-check-row", count: 14
  end

  test "completed journal creates a new cycle and refuses duplicate reopening" do
    journal = new_journal
    buy = journal.journal_entries.first
    patch journal_entry_path(buy), params: { journal_entry: { price: 100, quantity: 10 } }
    post trading_journal_journal_entries_path(journal), params: { side: "sell" }
    sale = journal.journal_entries.order(:id).last
    patch journal_entry_path(sale), params: { journal_entry: { price: 110, quantity: 10 } }
    assert_equal "completed", journal.reload.status
    post trading_journals_path, params: { stock_id: @stock.id, strategy: "swing" }
    assert_equal 2, @stock.trading_journals.count
    patch journal_entry_path(sale), params: { journal_entry: { quantity: 9 } }
    assert_equal 10, sale.reload.quantity
    assert_equal "completed", journal.reload.status
  end

  test "calendar shows drafts and every executed transaction on its date" do
    journal = new_journal
    get trading_journals_path
    assert_response :success
    assert_includes response.body, "검토 중"
    assert_select ".calendar-events .journal-block.swing", count: 1
    buy = journal.journal_entries.first
    patch journal_entry_path(buy), params: { journal_entry: { trade_date: Date.current - 2, price: 100, quantity: 10 } }
    post trading_journal_journal_entries_path(journal), params: { side: "sell" }
    sale = journal.journal_entries.order(:id).last
    patch journal_entry_path(sale), params: { journal_entry: { price: 110, quantity: 5 } }
    get trading_journals_path
    assert_select "a[href='#{trading_journal_path(journal, anchor: "entry-#{buy.id}")}']"
    assert_select "a[href='#{trading_journal_path(journal, anchor: "entry-#{sale.id}")}']"
    get trading_journals_path(month: "invalid")
    assert_redirected_to trading_journals_path
  end

  test "time insertion and explicit reorder validate chronological holdings" do
    journal = new_journal
    buy = journal.journal_entries.first
    patch journal_entry_path(buy), params: { journal_entry: { trade_time: "10:00", price: 100, quantity: 10 } }
    post trading_journal_journal_entries_path(journal), params: { side: "sell" }
    sale = journal.journal_entries.order(:id).last
    patch journal_entry_path(sale), params: { journal_entry: { trade_time: "09:00", price: 120, quantity: 5 } }
    assert_nil sale.reload.quantity
    patch journal_entry_path(sale), params: { journal_entry: { trade_time: "11:00", price: 120, quantity: 5 } }
    post move_journal_entry_path(sale), params: { direction: "up" }
    assert_equal [ buy.id, sale.id ], journal.ordered_entries.pluck(:id)
  end

  test "login protects calendar and images and partial price is not recorded" do
    journal = new_journal
    buy = journal.journal_entries.first
    patch journal_entry_path(buy), params: { journal_entry: { price: 100 } }
    assert_nil buy.reload.price
    delete session_path
    get trading_journals_path
    assert_redirected_to new_session_path
    get journal_image_path(123)
    assert_redirected_to new_session_path
  end

  test "image uploads validate content and authenticated routes serve saved images" do
    journal = new_journal
    entry = journal.journal_entries.first
    Tempfile.create([ "journal-upload", ".png" ]) do |file|
      png = Vips::Image.black(2, 2).pngsave_buffer
      file.binmode
      file.write(png)
      file.flush
      upload = Rack::Test::UploadedFile.new(file.path, "image/png")
      patch journal_entry_path(entry), params: { journal_entry: { images: [ upload ] } }
      assert_equal 1, entry.reload.images.count
      image = entry.images.first
      get journal_image_path(image)
      assert_response :success
      assert_equal png, response.body.b
      delete session_path
      get journal_image_path(image)
      assert_redirected_to new_session_path
    end
  end

  test "market and weekly sector picks specify the intended journal strategy" do
    sector = Sector.create!(name: "일지 연결 검증")
    @stock.assign_sector!(sector: sector, effective_on: Date.current)
    snapshot = MarketSnapshot.create!(trade_date: Date.current, snapshot_type: "closing", status: "success")
    snapshot.snapshot_items.create!(stock: @stock)
    get market_overview_path(trade_date: Date.current, snapshot_type: "closing")
    assert_response :success
    assert_select "form[action='#{trading_journals_path}'] input[name='strategy'][value='closing']"
    get weekly_sector_stock_path(sector)
    assert_response :success
    assert_select "form[action='#{trading_journals_path}'] input[name='strategy'][value='swing']"
  end

  private

  def new_journal
    post trading_journals_path, params: { stock_id: @stock.id, strategy: "swing" }
    TradingJournal.last
  end
end
