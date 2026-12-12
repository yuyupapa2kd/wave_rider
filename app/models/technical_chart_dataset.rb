class TechnicalChartDataset < ApplicationRecord
  belongs_to :stock

  validates :stock_id, uniqueness: true

  scope :summaries, -> { select(:id, :stock_id, :trade_date, :captured_at, :attempted_at, :error_message, :metrics) }
end
