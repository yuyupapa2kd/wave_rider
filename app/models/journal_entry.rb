class JournalEntry < ApplicationRecord
  belongs_to :trading_journal
  has_many :journal_chart_snapshots, dependent: :destroy
  has_many_attached :images
  validates :side, inclusion: { in: %w[buy sell] }
  validates :trade_date, presence: true
  validates :trade_time, format: { with: /\A(?:[01]\d|2[0-3]):[0-5]\d\z/ }, allow_blank: true
  validates :quantity, numericality: { only_integer: true, greater_than: 0 }, allow_nil: true
  validates :price, numericality: { greater_than: 0 }, allow_nil: true
  validate :paired_price_and_quantity
  validate :attachment_limits

  def executed?
    price.present? && quantity.present?
  end

  private

  def paired_price_and_quantity
    errors.add(:base, "가격과 수량을 함께 입력하거나 둘 다 비워 주세요.") if price.present? != quantity.present?
    errors.add(:trade_date, "미래 날짜에 실제 거래를 기록할 수 없습니다.") if executed? && trade_date && trade_date > Date.current
  end

  def attachment_limits
    images.each do |image|
      errors.add(:images, "PNG/JPEG/WebP만 첨부할 수 있습니다.") unless image.content_type.in?(%w[image/png image/jpeg image/webp])
      errors.add(:images, "파일당 10MB 이하로 첨부해 주세요.") if image.byte_size > 10.megabytes
    end
  end
end
