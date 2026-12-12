class JournalChartSnapshot < ApplicationRecord
  belongs_to :journal_entry
  has_one_attached :daily_image
  has_one_attached :weekly_image
  KINDS = { "provisional" => "장중 미확정", "final" => "장 마감 확정", "reconstructed" => "과거 날짜 기준 재구성" }.freeze
  validates :kind, inclusion: { in: KINDS.keys }
  validates :status, inclusion: { in: %w[pending ready failed] }
end
