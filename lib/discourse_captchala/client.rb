# frozen_string_literal: true

require "net/http"
require "json"
require "uri"

module DiscourseCaptchala
  # Server-side calls to the CaptchaLa API.
  #
  # Behaviour follows the official SDKs (captchala-php 1.2.9):
  #   - pass tokens are validated on VALIDATE_URL, offline_ tokens on
  #     BACKUP_VALIDATE_URL;
  #   - client-only tokens (client_ / co_) are accepted only when neither the
  #     main nor the backup API can be reached from this server;
  #   - the visitor's IP address is never sent.
  module Client
    VALIDATE_URL = "https://verify.captcha.la/v1/validate"
    BACKUP_VALIDATE_URL = "https://fallbackapiv1.captchala.com/api/validate"
    ISSUE_URL = "https://verify.captcha.la/v1/server/challenge/issue"

    REQUEST_TIMEOUT = 5
    PROBE_TIMEOUT = 2
    REACHABLE_CACHE_SECONDS = 30
    UNREACHABLE_CACHE_SECONDS = 5

    OFFLINE_PREFIX = "offline_"
    CLIENT_ONLY_PREFIXES = %w[client_ co_].freeze

    @probe_cache = {}
    @probe_mutex = Mutex.new

    module_function

    def configured?
      !SiteSetting.captchala_app_key.to_s.empty? && !SiteSetting.captchala_app_secret.to_s.empty?
    end

    # => { valid: true, action:, test: } or { valid: false, error: }
    def validate(token)
      token = token.to_s.strip
      return { valid: false, error: "empty_token" } if token.empty?
      return validate_client_only if client_only?(token)

      url = token.start_with?(OFFLINE_PREFIX) ? BACKUP_VALIDATE_URL : VALIDATE_URL
      env = request(url, { pass_token: token, keep_token: false }, REQUEST_TIMEOUT)
      return { valid: false, error: "request_failed" } if env.nil?

      data = env["data"].is_a?(Hash) ? env["data"] : {}
      if env["code"] == 0 && (data["valid"] == true || data["ok"] == true)
        { valid: true, action: data["action"]&.to_s, test: data["test"] == true }
      else
        { valid: false, error: (data["error"] || env["error"] || env["msg"] || "unknown_error").to_s }
      end
    end

    # => { token: "sct_..." } or { token: nil, error: }
    def issue_server_token(action, ttl: 300, max_uses: 3)
      env = request(ISSUE_URL, { action: action, ttl: ttl, max_uses: max_uses }, REQUEST_TIMEOUT)
      return { token: nil, error: "request_failed" } if env.nil?

      data = env["data"].is_a?(Hash) ? env["data"] : {}
      token = data["server_token"].to_s
      if env["code"] == 0 && !token.empty?
        { token: token }
      else
        { token: nil, error: (env["error"] || data["error"] || "unknown_error").to_s }
      end
    end

    def client_only?(token)
      CLIENT_ONLY_PREFIXES.any? { |p| token.start_with?(p) }
    end

    def validate_client_only
      [VALIDATE_URL, BACKUP_VALIDATE_URL].each do |url|
        return { valid: false, error: "client_only_rejected_api_reachable" } if reachable?(url)
      end
      Rails.logger.warn("[discourse-captchala] client-only token accepted: API unreachable")
      { valid: true, action: nil, test: false, client_only: true }
    end

    def reachable?(url)
      now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      cached = @probe_mutex.synchronize { @probe_cache[url] }
      return cached[:reachable] if cached && cached[:until] > now

      reachable = !raw_post(url, { pass_token: "", keep_token: true }, PROBE_TIMEOUT).nil?
      ttl = reachable ? REACHABLE_CACHE_SECONDS : UNREACHABLE_CACHE_SECONDS
      @probe_mutex.synchronize { @probe_cache[url] = { reachable: reachable, until: now + ttl } }
      reachable
    end

    # Decoded {code, msg, data} envelope, or nil on transport errors.
    # A code:0 body on a non-2xx status is never treated as success.
    def request(url, payload, timeout)
      res = raw_post(url, payload, timeout)
      return nil if res.nil?

      env = JSON.parse(res.body.to_s) rescue nil
      return nil unless env.is_a?(Hash)

      if !res.is_a?(Net::HTTPSuccess) && env["code"] == 0
        env["code"] = -1
        env["msg"] ||= "http_#{res.code}"
      end
      env
    end

    def raw_post(url, payload, timeout)
      uri = URI.parse(url)
      http = Net::HTTP.new(uri.host, uri.port)
      http.use_ssl = true
      http.open_timeout = timeout
      http.read_timeout = timeout
      http.write_timeout = timeout if http.respond_to?(:write_timeout=)

      req =
        Net::HTTP::Post.new(
          uri.request_uri,
          {
            "Content-Type" => "application/json",
            "Accept" => "application/json",
            "X-App-Key" => SiteSetting.captchala_app_key.to_s,
            "X-App-Secret" => SiteSetting.captchala_app_secret.to_s,
          },
        )
      req.body = payload.to_json
      http.request(req)
    rescue StandardError => e
      Rails.logger.warn("[discourse-captchala] request failed: #{e.class}: #{e.message}")
      nil
    end
  end
end
