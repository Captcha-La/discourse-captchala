# frozen_string_literal: true

module DiscourseCaptchala
  # Canonical action constants for the CaptchaLa per-action policy gate.
  #
  # 1:1 mirror of the PHP `Captchala\Cms\Action` enum (sdk/php/src/Cms/Action.php)
  # and the TS export from `@captcha-la/saas-app-core`. End users do not pick
  # an action — the integration code hard-codes the right one for each
  # protection point.
  #
  # See spec §4.3 (cms-plugins-design.md): the full list is 13 actions; we
  # only use a subset (REGISTER, LOST_PASSWORD) on Discourse but ship the
  # whole set so future protection points can pick the right token.
  module Actions
    LOGIN          = "login"
    REGISTER       = "register"
    LOST_PASSWORD  = "lost_password"
    RESET_PASSWORD = "reset_password"
    COMMENT        = "comment"
    CHECKOUT       = "checkout"
    PAY_FOR_ORDER  = "pay_for_order"
    ACCOUNT_CREATE = "account_create"
    FORUM_POST     = "forum_post"
    FORUM_REGISTER = "forum_register"
    PM_SEND        = "pm_send"
    CONTACT_FORM   = "contact_form"
    GENERIC_FORM   = "generic_form"

    ALL = [
      LOGIN,
      REGISTER,
      LOST_PASSWORD,
      RESET_PASSWORD,
      COMMENT,
      CHECKOUT,
      PAY_FOR_ORDER,
      ACCOUNT_CREATE,
      FORUM_POST,
      FORUM_REGISTER,
      PM_SEND,
      CONTACT_FORM,
      GENERIC_FORM,
    ].freeze

    module_function

    def valid?(action)
      ALL.include?(action.to_s)
    end
  end
end
