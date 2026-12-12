class TechnicalChartRun < ApplicationRecord
  validates :trade_date, presence: true, uniqueness: true
  validates :status, inclusion: { in: %w[pending running success partial failed closed] }
end
