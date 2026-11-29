# frozen_string_literal: true

module DiscourseCaptchala
  # before_action checks added to the protected Discourse controllers.
  # Requests made with an API key are not challenged.
  module UsersControllerExtension
    extend ActiveSupport::Concern

    included { before_action :captchala_check_signup, only: [:create] }

    private

    def captchala_check_signup
      return unless SiteSetting.captchala_protect_signup
      return if is_api?
      msg = DiscourseCaptchala::Guard.check(params, DiscourseCaptchala::Actions::REGISTER)
      render json: { success: false, message: msg } if msg
    end
  end

  module SessionControllerExtension
    extend ActiveSupport::Concern

    included do
      before_action :captchala_check_login, only: [:create]
      before_action :captchala_check_forgot_password, only: [:forgot_password]
      # Email-code login exists on recent Discourse only.
      if method_defined?(:create_login_code)
        before_action :captchala_check_login_code, only: [:create_login_code]
      end
    end

    private

    def captchala_check_login
      return unless SiteSetting.captchala_protect_login
      return if is_api?
      msg = DiscourseCaptchala::Guard.check(params, DiscourseCaptchala::Actions::LOGIN)
      render json: { error: msg } if msg
    end

    def captchala_check_forgot_password
      return unless SiteSetting.captchala_protect_password_reset
      return if is_api? || current_user&.staff?
      msg = DiscourseCaptchala::Guard.check(params, DiscourseCaptchala::Actions::LOST_PASSWORD)
      render_json_error(msg) if msg
    end

    # Email-code login and signup: the request that sends the code is
    # checked. Verifying the code needs no second token, because a code
    # only exists after a checked request mailed it to that inbox.
    def captchala_check_login_code
      return unless SiteSetting.captchala_protect_login_code
      return if is_api?
      msg = DiscourseCaptchala::Guard.check(params, captchala_login_code_action)
      render json: { success: false, message: msg } if msg
    end

    def captchala_login_code_action
      if params[:invite_key].present? || ActiveModel::Type::Boolean.new.cast(params[:signup])
        DiscourseCaptchala::Actions::REGISTER
      else
        DiscourseCaptchala::Actions::LOGIN
      end
    end
  end

  module InvitesControllerExtension
    extend ActiveSupport::Concern

    included { before_action :captchala_check_invite, only: [:perform_accept_invitation] }

    private

    def captchala_check_invite
      return unless SiteSetting.captchala_protect_invite
      return if is_api?
      msg = DiscourseCaptchala::Guard.check(params, DiscourseCaptchala::Actions::REGISTER)
      render json: { success: false, message: msg } if msg
    end
  end
end
