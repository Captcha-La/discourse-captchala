# frozen_string_literal: true

module DiscourseCaptchala
  # POST /captchala/server-token  { "action_name": "register" }
  #
  # Issues a one-time server token (sct_...) for the browser widget. The
  # protected forms are anonymous, so this endpoint is too; it is
  # rate-limited per visitor on this site.
  #
  #   200 { "server_token": "sct_..." }
  #   400 { "error": "invalid_action" }
  #   429 { "error": "rate_limit_exceeded" }
  #   503 { "error": "app_disabled" | "request_failed" | ... }
  class ServerTokenController < ::ApplicationController
    requires_plugin DiscourseCaptchala::PLUGIN_NAME

    skip_before_action :check_xhr, raise: false
    skip_before_action :preload_json, raise: false
    skip_before_action :redirect_to_login_if_required, raise: false
    skip_before_action :redirect_to_profile_if_required, raise: false

    ISSUABLE = [Actions::REGISTER, Actions::LOGIN, Actions::LOST_PASSWORD].freeze

    def create
      unless SiteSetting.captchala_enabled && DiscourseCaptchala::Client.configured?
        return render json: { error: "app_disabled" }, status: :service_unavailable
      end

      # params[:action] is reserved by Rails, so the CaptchaLa action is sent
      # as action_name.
      action = params[:action_name].to_s
      return render json: { error: "invalid_action" }, status: :bad_request if ISSUABLE.exclude?(action)

      RateLimiter.new(nil, "captchala-issue-#{request.remote_ip}", 20, 1.minute).performed!

      result = DiscourseCaptchala::Client.issue_server_token(action)
      if result[:token]
        render json: { server_token: result[:token] }
      else
        render json: { error: result[:error] || "request_failed" }, status: :service_unavailable
      end
    rescue RateLimiter::LimitExceeded
      render json: { error: "rate_limit_exceeded" }, status: :too_many_requests
    end
  end
end
