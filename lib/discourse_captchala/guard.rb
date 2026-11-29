# frozen_string_literal: true

module DiscourseCaptchala
  # Server-side check shared by the protected Discourse endpoints.
  #
  # The pass token arrives as the `captchala_token` request parameter. Each
  # protected request validates it exactly once; the token is single-use.
  module Guard
    TOKEN_PARAM = :captchala_token

    module_function

    # Returns nil when the request may proceed, otherwise the error message
    # to show to the visitor.
    def check(params, expected_action)
      return nil unless SiteSetting.captchala_enabled
      return nil unless Client.configured?

      token = params[TOKEN_PARAM].to_s.strip
      return Errors.standardize("empty_token") if token.empty?

      result = Client.validate(token)
      return Errors.standardize(result[:error]) unless result[:valid]

      # Test keys answer with action "test"; real tokens must match.
      if !result[:test] && result[:action].present? && result[:action] != expected_action
        return Errors.standardize("token_action_mismatch")
      end

      nil
    end
  end
end
