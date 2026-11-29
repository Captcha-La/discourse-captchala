# frozen_string_literal: true

require "rails_helper"

RSpec.describe DiscourseCaptchala::Client do
  it "registers its site settings" do
    %i[
      captchala_enabled
      captchala_app_key
      captchala_app_secret
      captchala_lang
      captchala_protect_signup
      captchala_protect_login
      captchala_protect_password_reset
      captchala_protect_invite
    ].each { |s| expect(SiteSetting.respond_to?(s)).to eq(true) }
    expect(SiteSetting.all_settings.map { |s| s[:setting].to_s }.grep(/captchala.*(url|base|host)/)).to be_empty
  end

  it "uses the CaptchaLa endpoints" do
    expect(DiscourseCaptchala::Client::VALIDATE_URL).to eq("https://verify.captcha.la/v1/validate")
    expect(DiscourseCaptchala::Client::ISSUE_URL).to eq(
      "https://verify.captcha.la/v1/server/challenge/issue",
    )
    expect(DiscourseCaptchala::Client::BACKUP_VALIDATE_URL).to eq(
      "https://fallbackapiv1.captchala.com/api/validate",
    )
  end

  it "never leaks raw error codes" do
    expect(DiscourseCaptchala::Errors.standardize("totally_made_up_code")).not_to include(
      "totally_made_up_code",
    )
  end
end
