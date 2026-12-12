class CreateTechnicalChartData < ActiveRecord::Migration[8.1]
  def change
    create_table :technical_chart_datasets do |t|
      t.references :stock, null: false, foreign_key: true, index: { unique: true }
      t.date :trade_date
      t.datetime :captured_at
      t.datetime :attempted_at
      t.text :error_message
      t.jsonb :daily, null: false, default: []
      t.jsonb :weekly, null: false, default: []
      t.jsonb :metrics, null: false, default: {}
      t.timestamps
    end

    create_table :technical_chart_runs do |t|
      t.date :trade_date, null: false, index: { unique: true }
      t.string :status, null: false, default: "pending"
      t.integer :total_count, null: false, default: 0
      t.integer :success_count, null: false, default: 0
      t.integer :failure_count, null: false, default: 0
      t.integer :attempts, null: false, default: 0
      t.datetime :started_at
      t.datetime :completed_at
      t.text :error_message
      t.timestamps
    end
  end
end
