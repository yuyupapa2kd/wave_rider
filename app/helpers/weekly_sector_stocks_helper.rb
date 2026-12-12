module WeeklySectorStocksHelper
  def technical_value(value, suffix: "%", signed: true)
    return "자료 부족" if value.nil?

    "#{'+' if signed && value.positive?}#{number_with_precision(value, precision: 2, delimiter: ',')}#{suffix}"
  end

  def technical_run_status(run)
    return "최초 수집 대기" unless run

    { "pending" => "대기", "running" => "수집 중", "success" => "완료", "partial" => "일부 실패", "failed" => "실패", "closed" => "휴장일" }.fetch(run.status)
  end
end
