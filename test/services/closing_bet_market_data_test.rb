require "test_helper"

class ClosingBetMarketDataTest < ActiveSupport::TestCase
  test "official security attributes exclude restricted instruments" do
    ordinary = { "marketCode" => "0", "orderWarning" => "0", "auditInfo" => "정상", "state" => "증거금20%", "upSizeName" => "대형주", "name" => "삼성전자" }
    assert ClosingBet::MarketData.eligible?(ordinary)
    [ { "marketCode" => "8" }, { "orderWarning" => "3" }, { "auditInfo" => "관리종목" },
      { "state" => "거래정지" }, { "upSizeName" => "" }, { "name" => "삼성전자우" }, { "name" => "기업스팩1호" } ].each do |attributes|
      assert_not ClosingBet::MarketData.eligible?(ordinary.merge(attributes))
    end
  end

  test "missing security status is not treated as normal" do
    assert_not ClosingBet::MarketData.eligible?({ "marketCode" => "0", "name" => "정보누락" })
  end

  test "pagination refuses repeated cursor instead of silently truncating" do
    client = Object.new
    client.define_singleton_method(:post) { |*args, **kwargs| { "rows" => [ 1 ] } }
    client.define_singleton_method(:last_response_headers) { { "cont-yn" => "Y", "next-key" => "same" } }
    assert_raises(RuntimeError) { ClosingBet::MarketData.new(client: client).pages("test", "/test", {}, "rows") }
  end
end
