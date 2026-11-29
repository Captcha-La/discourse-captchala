# frozen_string_literal: true

# name: discourse-captchala
# about: CaptchaLa CAPTCHA for the Discourse signup, login, email-code, forgot-password and invite forms.
# meta_topic_id: TBD
# version: 1.0.0
# authors: CaptchaLa
# url: https://github.com/Captcha-La/discourse-captchala
# required_version: 3.0.0

enabled_site_setting :captchala_enabled

register_asset "stylesheets/captchala.scss"

extend_content_security_policy(script_src: %w[https://cdn.captcha-cdn.net])

# Copyright (c) 2026 CaptchaLa. Released under the MIT License (see LICENSE).
# Protected endpoints (validated on the server, see Guard):
#   POST /u                          signup            action "register"
#   POST /session                    login             action "login"
#   POST /session/forgot_password    forgot password   action "lost_password"
#   PUT  /invites/show/:id           accept invite     action "register"
#   POST /session/login-code         send email code   action "login", or
#                                    "register" for signup and invites
# The browser opens the CaptchaLa challenge with a one-time server token from
# POST /captchala/server-token and sends the pass token as `captchala_token`.
module ::DiscourseCaptchala
  PLUGIN_NAME = "discourse-captchala"
end

after_initialize do
  require_relative "lib/discourse_captchala/actions"
  require_relative "lib/discourse_captchala/errors"
  require_relative "lib/discourse_captchala/client"
  require_relative "lib/discourse_captchala/guard"
  require_relative "app/controllers/discourse_captchala/server_token_controller"

  Discourse::Application.routes.prepend do
    post "/captchala/server-token" => "discourse_captchala/server_token#create"
  end

  require_relative "lib/discourse_captchala/controller_extensions"

  reloadable_patch do
    ::UsersController.include(DiscourseCaptchala::UsersControllerExtension)
    ::SessionController.include(DiscourseCaptchala::SessionControllerExtension)
    ::InvitesController.include(DiscourseCaptchala::InvitesControllerExtension)
  end
end
