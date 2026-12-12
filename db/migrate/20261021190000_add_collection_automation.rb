class AddCollectionAutomation < ActiveRecord::Migration[8.1]
  def change
    change_table :market_snapshots do |t|
      t.integer :automation_version, default: 0, null: false
      t.datetime :scheduled_at, :capture_deadline, :prepared_at, :core_enqueued_at, :core_requested_at, :core_received_at
      t.datetime :last_progress_at, :lease_expires_at, :next_retry_at, :enrichment_deadline, :global_attempted_at
      t.string :lease_token
      t.integer :attempts, default: 0, null: false
      t.jsonb :core_payload, default: [], null: false
    end
    add_index :market_snapshots, [ :automation_version, :status, :next_retry_at ], name: :index_snapshots_for_recovery
    change_table :snapshot_items do |t|
      t.string :metrics_state, default: "pending", null: false
      t.string :metrics_error
      t.integer :metrics_attempts, default: 0, null: false
      t.datetime :metrics_observed_at, :metrics_retry_at
    end
    # Existing verified history is preserved as legacy data, never recaptured.
    reversible do |dir|
      dir.up do
        execute "UPDATE snapshot_items SET metrics_state = 'complete' WHERE id IN (SELECT DISTINCT snapshot_item_id FROM daily_metrics)"
      end
    end
  end
end
