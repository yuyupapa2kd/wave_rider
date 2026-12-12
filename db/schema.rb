# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_10_21_190000) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"

  create_table "active_storage_attachments", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.datetime "created_at", null: false
    t.string "name", null: false
    t.bigint "record_id", null: false
    t.string "record_type", null: false
    t.index ["blob_id"], name: "index_active_storage_attachments_on_blob_id"
    t.index ["record_type", "record_id", "name", "blob_id"], name: "index_active_storage_attachments_uniqueness", unique: true
  end

  create_table "active_storage_blobs", force: :cascade do |t|
    t.bigint "byte_size", null: false
    t.string "checksum"
    t.string "content_type"
    t.datetime "created_at", null: false
    t.string "filename", null: false
    t.string "key", null: false
    t.text "metadata"
    t.string "service_name", null: false
    t.index ["key"], name: "index_active_storage_blobs_on_key", unique: true
  end

  create_table "active_storage_variant_records", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.string "variation_digest", null: false
    t.index ["blob_id", "variation_digest"], name: "index_active_storage_variant_records_uniqueness", unique: true
  end

  create_table "collection_logs", force: :cascade do |t|
    t.string "api_id"
    t.datetime "created_at", null: false
    t.jsonb "details", default: {}, null: false
    t.string "endpoint"
    t.string "level", default: "info", null: false
    t.bigint "market_snapshot_id"
    t.text "message"
    t.datetime "occurred_at", null: false
    t.integer "response_code"
    t.string "stage", null: false
    t.datetime "updated_at", null: false
    t.index ["level", "stage"], name: "index_collection_logs_on_level_and_stage"
    t.index ["market_snapshot_id", "occurred_at"], name: "index_collection_logs_on_market_snapshot_id_and_occurred_at"
    t.index ["market_snapshot_id"], name: "index_collection_logs_on_market_snapshot_id"
  end

  create_table "daily_metrics", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.decimal "execution_strength", precision: 10, scale: 2
    t.bigint "foreign_net_purchase"
    t.bigint "individual_net_purchase"
    t.bigint "institution_net_purchase"
    t.date "metric_date", null: false
    t.bigint "pension_net_purchase"
    t.jsonb "raw_investor_payload", default: {}, null: false
    t.jsonb "raw_strength_payload", default: {}, null: false
    t.bigint "snapshot_item_id", null: false
    t.datetime "updated_at", null: false
    t.index ["snapshot_item_id", "metric_date"], name: "index_daily_metrics_on_snapshot_item_id_and_metric_date", unique: true
    t.index ["snapshot_item_id"], name: "index_daily_metrics_on_snapshot_item_id"
  end

  create_table "global_asset_snapshots", force: :cascade do |t|
    t.string "asset_code", null: false
    t.datetime "captured_at", null: false
    t.string "category", null: false
    t.integer "category_position", null: false
    t.decimal "change_rate", precision: 12, scale: 6, null: false
    t.decimal "change_value", precision: 20, scale: 6, null: false
    t.datetime "created_at", null: false
    t.string "name", null: false
    t.integer "position", null: false
    t.decimal "price", precision: 20, scale: 6, null: false
    t.jsonb "raw_payload", default: {}, null: false
    t.string "snapshot_type", null: false
    t.string "source", null: false
    t.string "source_symbol", null: false
    t.date "trade_date", null: false
    t.datetime "updated_at", null: false
    t.index ["trade_date", "snapshot_type", "asset_code"], name: "idx_on_trade_date_snapshot_type_asset_code_0d77c8c4a5", unique: true
    t.index ["trade_date", "snapshot_type", "category_position", "position"], name: "idx_on_trade_date_snapshot_type_category_position_p_5a923f338a"
  end

  create_table "journal_chart_snapshots", force: :cascade do |t|
    t.datetime "captured_at"
    t.datetime "created_at", null: false
    t.text "error_message"
    t.bigint "journal_entry_id", null: false
    t.string "kind", null: false
    t.jsonb "source_data", default: {}, null: false
    t.string "status", default: "pending", null: false
    t.date "trade_date", null: false
    t.datetime "updated_at", null: false
    t.index ["journal_entry_id", "trade_date", "kind"], name: "unique_journal_chart_version", unique: true
    t.index ["journal_entry_id"], name: "index_journal_chart_snapshots_on_journal_entry_id"
  end

  create_table "journal_entries", force: :cascade do |t|
    t.jsonb "checklist", default: {}, null: false
    t.datetime "created_at", null: false
    t.text "feedback"
    t.integer "lock_version", default: 0, null: false
    t.integer "position", default: 1, null: false
    t.decimal "price", precision: 20, scale: 4
    t.bigint "quantity"
    t.text "reason"
    t.string "side", null: false
    t.date "trade_date", null: false
    t.string "trade_time"
    t.bigint "trading_journal_id", null: false
    t.datetime "updated_at", null: false
    t.index ["trading_journal_id"], name: "index_journal_entries_on_trading_journal_id"
  end

  create_table "leader_selections", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "market_snapshot_id", null: false
    t.bigint "sector_id", null: false
    t.bigint "stock_id", null: false
    t.datetime "updated_at", null: false
    t.index ["market_snapshot_id", "sector_id"], name: "index_leader_selections_on_market_snapshot_id_and_sector_id", unique: true
    t.index ["market_snapshot_id", "stock_id"], name: "index_leader_selections_on_market_snapshot_id_and_stock_id", unique: true
    t.index ["market_snapshot_id"], name: "index_leader_selections_on_market_snapshot_id"
    t.index ["sector_id"], name: "index_leader_selections_on_sector_id"
    t.index ["stock_id"], name: "index_leader_selections_on_stock_id"
  end

  create_table "market_snapshots", force: :cascade do |t|
    t.integer "attempts", default: 0, null: false
    t.integer "automation_version", default: 0, null: false
    t.datetime "capture_deadline"
    t.datetime "completed_at"
    t.datetime "core_enqueued_at"
    t.jsonb "core_payload", default: [], null: false
    t.datetime "core_received_at"
    t.datetime "core_requested_at"
    t.datetime "created_at", null: false
    t.datetime "enrichment_deadline"
    t.datetime "failed_at"
    t.text "failure_message"
    t.datetime "global_attempted_at"
    t.datetime "last_progress_at"
    t.datetime "lease_expires_at"
    t.string "lease_token"
    t.datetime "next_retry_at"
    t.datetime "prepared_at"
    t.datetime "scheduled_at"
    t.string "snapshot_type", null: false
    t.datetime "started_at"
    t.string "status", default: "pending", null: false
    t.date "trade_date", null: false
    t.datetime "updated_at", null: false
    t.index ["automation_version", "status", "next_retry_at"], name: "index_snapshots_for_recovery"
    t.index ["trade_date", "snapshot_type"], name: "index_market_snapshots_on_trade_date_and_snapshot_type", unique: true
    t.index ["trade_date", "status"], name: "index_market_snapshots_on_trade_date_and_status"
  end

  create_table "sector_assignments", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.date "effective_on", null: false
    t.bigint "sector_id", null: false
    t.bigint "stock_id", null: false
    t.datetime "updated_at", null: false
    t.index ["sector_id"], name: "index_sector_assignments_on_sector_id"
    t.index ["stock_id", "effective_on"], name: "index_sector_assignments_on_stock_id_and_effective_on", unique: true
    t.index ["stock_id"], name: "index_sector_assignments_on_stock_id"
  end

  create_table "sectors", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "name", null: false
    t.datetime "updated_at", null: false
    t.index ["name"], name: "index_sectors_on_name", unique: true
  end

  create_table "snapshot_items", force: :cascade do |t|
    t.decimal "change_rate", precision: 8, scale: 4, default: "0.0", null: false
    t.datetime "created_at", null: false
    t.integer "current_price", default: 0, null: false
    t.bigint "market_snapshot_id", null: false
    t.integer "metrics_attempts", default: 0, null: false
    t.string "metrics_error"
    t.datetime "metrics_observed_at"
    t.datetime "metrics_retry_at"
    t.string "metrics_state", default: "pending", null: false
    t.jsonb "raw_payload", default: {}, null: false
    t.bigint "stock_id", null: false
    t.bigint "trade_value", default: 0, null: false
    t.datetime "updated_at", null: false
    t.integer "volume", default: 0, null: false
    t.index ["market_snapshot_id", "stock_id"], name: "index_snapshot_items_on_market_snapshot_id_and_stock_id", unique: true
    t.index ["market_snapshot_id", "trade_value"], name: "index_snapshot_items_on_market_snapshot_id_and_trade_value"
    t.index ["market_snapshot_id"], name: "index_snapshot_items_on_market_snapshot_id"
    t.index ["stock_id"], name: "index_snapshot_items_on_stock_id"
  end

  create_table "stocks", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "market"
    t.string "name", null: false
    t.string "ticker", null: false
    t.datetime "updated_at", null: false
    t.index ["ticker"], name: "index_stocks_on_ticker", unique: true
  end

  create_table "technical_chart_datasets", force: :cascade do |t|
    t.datetime "attempted_at"
    t.datetime "captured_at"
    t.datetime "created_at", null: false
    t.jsonb "daily", default: [], null: false
    t.text "error_message"
    t.jsonb "metrics", default: {}, null: false
    t.bigint "stock_id", null: false
    t.date "trade_date"
    t.datetime "updated_at", null: false
    t.jsonb "weekly", default: [], null: false
    t.index ["stock_id"], name: "index_technical_chart_datasets_on_stock_id", unique: true
  end

  create_table "technical_chart_runs", force: :cascade do |t|
    t.integer "attempts", default: 0, null: false
    t.datetime "completed_at"
    t.datetime "created_at", null: false
    t.text "error_message"
    t.integer "failure_count", default: 0, null: false
    t.datetime "started_at"
    t.string "status", default: "pending", null: false
    t.integer "success_count", default: 0, null: false
    t.integer "total_count", default: 0, null: false
    t.date "trade_date", null: false
    t.datetime "updated_at", null: false
    t.index ["trade_date"], name: "index_technical_chart_runs_on_trade_date", unique: true
  end

  create_table "trading_journals", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.integer "lock_version", default: 0, null: false
    t.date "review_date", null: false
    t.string "status", default: "draft", null: false
    t.bigint "stock_id", null: false
    t.string "strategy", null: false
    t.datetime "updated_at", null: false
    t.index ["stock_id", "strategy"], name: "unique_active_trading_journal", unique: true, where: "((status)::text = ANY ((ARRAY['draft'::character varying, 'holding'::character varying])::text[]))"
    t.index ["stock_id"], name: "index_trading_journals_on_stock_id"
  end

  add_foreign_key "active_storage_attachments", "active_storage_blobs", column: "blob_id"
  add_foreign_key "active_storage_variant_records", "active_storage_blobs", column: "blob_id"
  add_foreign_key "collection_logs", "market_snapshots"
  add_foreign_key "daily_metrics", "snapshot_items"
  add_foreign_key "journal_chart_snapshots", "journal_entries"
  add_foreign_key "journal_entries", "trading_journals"
  add_foreign_key "leader_selections", "market_snapshots"
  add_foreign_key "leader_selections", "sectors"
  add_foreign_key "leader_selections", "stocks"
  add_foreign_key "sector_assignments", "sectors"
  add_foreign_key "sector_assignments", "stocks"
  add_foreign_key "snapshot_items", "market_snapshots"
  add_foreign_key "snapshot_items", "stocks"
  add_foreign_key "technical_chart_datasets", "stocks"
  add_foreign_key "trading_journals", "stocks"
end
