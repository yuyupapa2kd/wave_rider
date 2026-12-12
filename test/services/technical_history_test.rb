require "test_helper"

class TechnicalHistoryTest < ActiveSupport::TestCase
  class ScriptedClient
    attr_reader :calls, :last_response_headers

    def initialize(pages)
      @pages = pages
      @calls = []
    end

    def post(endpoint, api_id, body, **headers)
      @calls << { endpoint: endpoint, api_id: api_id, body: body, headers: headers }
      response, @last_response_headers = @pages.shift
      response
    end
  end

  test "regular KRX pagination preserves latest adjustment date and accepts alphabetic stock codes" do
    client = ScriptedClient.new([
      [ { "result_list" => [ bar("20261020", "-120"), bar("20261019", "+110") ] }, { "cont-yn" => "Y", "next-key" => "page-2" } ],
      [ { "result_list" => [ bar("20261019", "110"), bar("20190101", "100") ] }, { "cont-yn" => "N" } ]
    ])
    result = TechnicalAnalysis::History.new(client: client).fetch("0017J0", Date.new(2026, 10, 20))
    assert_equal [ "2019-01-01", "2026-10-19", "2026-10-20" ], result.map { |row| row["time"] }
    assert_equal 120, result.last["close"]
    assert_equal [ "ka11081" ], client.calls.map { |call| call[:api_id] }.uniq
    assert_equal [ "20261020" ], client.calls.map { |call| call[:body][:base_dt] }.uniq
    assert_equal [ "0017J0" ], client.calls.map { |call| call[:body][:stk_cd] }.uniq
    assert_equal "Y", client.calls.last[:headers][:cont_yn]
    assert_equal "page-2", client.calls.last[:headers][:next_key]
  end

  test "repeated continuation key fails rather than silently saving incomplete history" do
    page = [ { "result_list" => [ bar("20261020", "120") ] }, { "cont-yn" => "Y", "next-key" => "same" } ]
    client = ScriptedClient.new([ page, page ])
    assert_raises(RuntimeError) { TechnicalAnalysis::History.new(client: client).fetch("005930", Date.new(2026, 10, 20)) }
    assert_equal 2, client.calls.size
  end

  private

  def bar(date, close)
    { "dt" => date, "open_pric" => "100", "high_pric" => "150", "low_pric" => "90", "cur_prc" => close, "trde_qty" => "1,000" }
  end
end
