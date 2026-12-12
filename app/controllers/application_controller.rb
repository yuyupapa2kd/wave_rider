class ApplicationController < ActionController::Base
  # Only allow modern browsers supporting webp images, web push, badges, import maps, CSS nesting, and CSS :has.
  allow_browser versions: :modern

  # Changes to the importmap will invalidate the etag for HTML responses
  stale_when_importmap_changes

  before_action :require_login

  helper_method :logged_in?, :collection_health_message, :collection_status_path

  private

  def collection_health_message
    return unless logged_in?
    health_path = Rails.root.join("tmp", "collection-health.json")
    if !Rails.env.test? && health_path.exist?
      health = JSON.parse(health_path.read)
      if Time.iso8601(health.fetch("observed_at")) < 3.minutes.ago || health["status"] != "healthy"
        return "자동 수집 점검 신호가 지연되고 있습니다. Mac 점검 프로세스가 복구를 시도합니다."
      end
    end
    automated = MarketSnapshot.where(automation_version: 1)
    @collection_problem = automated.where(trade_date: Date.current, status: "missed")
      .or(automated.where(status: "partial").where("trade_date >= ?", Date.current - 7)).order(trade_date: :desc).first
    if @collection_problem
      "#{@collection_problem.display_name}: 시점 자료 누락 또는 보완 기한 종료 항목이 있습니다. 수집 상태를 확인해 주세요."
    end
  rescue JSON::ParserError, KeyError, ArgumentError
    "자동 수집 상태를 확인하고 있습니다."
  end

  def collection_status_path
    market_overview_path(trade_date: @collection_problem&.trade_date || Date.current,
      snapshot_type: @collection_problem&.snapshot_type || "intraday")
  end

  def require_login
    redirect_to new_session_path unless logged_in?
  end

  def logged_in?
    session[:admin_authenticated] == true
  end
end
