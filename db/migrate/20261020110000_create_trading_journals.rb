class CreateTradingJournals < ActiveRecord::Migration[8.1]
  def change
    create_table :trading_journals do |t|
      t.references :stock, null: false, foreign_key: true
      t.string :strategy, null: false
      t.string :status, null: false, default: "draft"
      t.date :review_date, null: false
      t.integer :lock_version, null: false, default: 0
      t.timestamps
    end
    add_index :trading_journals, [ :stock_id, :strategy ], unique: true, where: "status IN ('draft', 'holding')", name: "unique_active_trading_journal"
    create_table :journal_entries do |t|
      t.references :trading_journal, null: false, foreign_key: true
      t.string :side, null: false
      t.date :trade_date, null: false
      t.string :trade_time
      t.integer :position, null: false, default: 1
      t.decimal :price, precision: 20, scale: 4
      t.bigint :quantity
      t.jsonb :checklist, null: false, default: {}
      t.text :reason
      t.text :feedback
      t.integer :lock_version, null: false, default: 0
      t.timestamps
    end
    create_table :journal_chart_snapshots do |t|
      t.references :journal_entry, null: false, foreign_key: true
      t.date :trade_date, null: false
      t.string :kind, null: false
      t.string :status, null: false, default: "pending"
      t.datetime :captured_at
      t.text :error_message
      t.jsonb :source_data, null: false, default: {}
      t.timestamps
    end
    add_index :journal_chart_snapshots, [ :journal_entry_id, :trade_date, :kind ], unique: true, name: "unique_journal_chart_version"
    create_table :active_storage_blobs do |t|
      t.string :key, null: false
      t.string :filename, null: false
      t.string :content_type
      t.text :metadata
      t.string :service_name, null: false
      t.bigint :byte_size, null: false
      t.string :checksum
      t.datetime :created_at, null: false
      t.index :key, unique: true
    end
    create_table :active_storage_attachments do |t|
      t.string :name, null: false
      t.references :record, null: false, polymorphic: true, index: false
      t.references :blob, null: false, foreign_key: { to_table: :active_storage_blobs }
      t.datetime :created_at, null: false
      t.index [ :record_type, :record_id, :name, :blob_id ], unique: true, name: "index_active_storage_attachments_uniqueness"
    end
    create_table :active_storage_variant_records do |t|
      t.belongs_to :blob, null: false, index: false, foreign_key: { to_table: :active_storage_blobs }
      t.string :variation_digest, null: false
      t.index [ :blob_id, :variation_digest ], unique: true, name: "index_active_storage_variant_records_uniqueness"
    end
  end
end
