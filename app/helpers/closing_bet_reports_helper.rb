module ClosingBetReportsHelper
  def cb_mark(value)
    case value
    when true then tag.span("충족", class: "cb-pass")
    when false then tag.span("미충족", class: "cb-fail")
    else tag.span("판단불가", class: "cb-unknown")
    end
  end

  def cb_pct(value, digits = 1)
    return "—" if value.nil?

    format("%+.#{digits}f%%", value)
  end

  def cb_signed(value)
    return "—" if value.nil?

    "#{value.positive? ? "+" : ""}#{number_with_delimiter(value)}"
  end

  def cb_change_class(value)
    return "is-flat" if value.to_f.zero?

    value.to_f.positive? ? "is-up" : "is-down"
  end

  def cb_chart(stock)
    metrics = stock.fetch("metrics")
    ClosingBet::CardChart.new(stock.fetch("chart", []), prior_high: metrics["prior_high"], prior_high_date: metrics["prior_high_date"]).svg.html_safe
  end

  def cb_flow_line(flows)
    return "수급 자료 없음" unless flows

    { "foreign" => "외인", "institution" => "기관", "pension" => "연기금" }
      .map { |key, label| "#{label} #{flows.dig(key, "buy_days")}/#{flows["days"]}일" }.join(" · ")
  end
end
