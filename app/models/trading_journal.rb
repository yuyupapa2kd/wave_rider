class TradingJournal < ApplicationRecord
  STRATEGIES = { "closing" => "종가배팅", "swing" => "스윙" }.freeze
  CHECKLISTS = {
    "closing" => [ "장대양봉 발생", "종가 기준 전고점 근접", "폭발적 거래량", "위꼬리 거의 없는 장대양봉", "충분한 기간/가격 조정", "외인/기관의 지속적 매수 포지션", "종합주가지수 상승", "메가트랜드" ],
    "swing" => [ "[주봉] 20선 상승 추세", "[주봉] 캔들 20선 위에 위치", "[주봉] MACD 0 이상", "[일봉] 20선과 이격도 낮음", "[일봉] Stochastic 골든크로스 발생", "[일봉] MACD 저점 우상향", "메가트랜드" ]
  }.freeze
  belongs_to :stock
  has_many :journal_entries, dependent: :destroy
  validates :strategy, inclusion: { in: STRATEGIES.keys }
  validates :review_date, presence: true
  validates :status, inclusion: { in: %w[draft holding completed] }

  def accounting
    JournalAccounting.new(ordered_entries.to_a)
  end

  def strategy_label
    STRATEGIES.fetch(strategy)
  end

  def ordered_entries
    journal_entries.order(:trade_date, :position, :id)
  end
end
