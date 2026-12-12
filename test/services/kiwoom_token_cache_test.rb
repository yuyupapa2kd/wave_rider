require "test_helper"

class KiwoomTokenCacheTest < ActiveSupport::TestCase
  class Source < Kiwoom::Client
    attr_reader :requests
    def initialize(**args)
      super
      @requests = 0
    end
    def request_json(*_args, **_kwargs)
      @requests += 1
      { "token" => "test-only-token", "expires_dt" => 2.hours.from_now.strftime("%Y%m%d%H%M%S") }
    end
  end

  test "preparation token is shared by separate jobs and corrupt expiry repairs itself" do
    key = "test-#{SecureRandom.uuid}"
    first = Source.new(app_key: key, secret_key: "test", request_delay: 0)
    second = Source.new(app_key: key, secret_key: "test", request_delay: 0)
    path = first.send(:token_path)
    begin
      first.send(:ensure_token!)
      second.send(:ensure_token!)
      assert_equal 1, first.requests
      assert_equal 0, second.requests
      assert_equal 0o600, path.stat.mode & 0o777
      path.write('{"expires_at":"invalid"}')
      third = Source.new(app_key: key, secret_key: "test", request_delay: 0)
      third.send(:ensure_token!)
      assert_equal 1, third.requests
    ensure
      path.delete if path.exist?
    end
  end
end
