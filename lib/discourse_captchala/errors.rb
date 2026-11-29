# frozen_string_literal: true

module DiscourseCaptchala
  # Maps backend error codes to user-friendly English messages.
  #
  # Mirrors `Captchala\Cms\Errors::standardize()` from the official PHP SDK
  # so that error wording is consistent across CaptchaLa plugins. Discourse's i18n stack picks up the
  # English string and translates it via `I18n.t`-style lookups when locales
  # are loaded; we go through `I18n.t("discourse_captchala.errors.<code>")`
  # so site operators can override individual messages without monkey-patching.
  #
  # Unknown / nil / empty codes fall back to the generic verification
  # message; raw codes are never shown to the visitor.
  module Errors
    GENERIC = "CAPTCHA verification did not pass. Please try again."

    KNOWN_CODES = %w[
      invalid_token
      empty_token
      unknown_error
      token_consumed
      token_expired
      token_action_mismatch
      test_always_fail
      client_only_rejected_api_reachable
      request_failed
      rate_limit_exceeded
      invalid_action
      invalid_app_key
      invalid_app_secret
      app_disabled
      issue_failed
    ].freeze

    module_function

    def standardize(code)
      return I18n.t("discourse_captchala.errors.generic", default: GENERIC) if code.nil? || code.to_s.empty?

      key = code.to_s
      if KNOWN_CODES.include?(key)
        I18n.t("discourse_captchala.errors.#{key}", default: GENERIC)
      else
        I18n.t("discourse_captchala.errors.generic", default: GENERIC)
      end
    end
  end
end
