# frozen_string_literal: true

require "rails_helper"

# Request specs for the server-side checks. The CaptchaLa API is stubbed with
# WebMock; set CAPTCHALA_LIVE=1 to run the "live" group against the real API
# with the public test keys instead.
RSpec.describe "CaptchaLa protection" do
  validate_url = "https://verify.captcha.la/v1/validate"
  issue_url = "https://verify.captcha.la/v1/server/challenge/issue"

  def stub_validate(valid:, error: nil, action: "test", test: true)
    data = valid ? { valid: true, action: action, test: test } : { valid: false, error: error }
    stub_request(:post, "https://verify.captcha.la/v1/validate").to_return(
      status: 200,
      body: { code: 0, data: data }.to_json,
    )
  end

  before do
    SiteSetting.captchala_enabled = true
    SiteSetting.captchala_app_key = "test_pass_7f3c9a2e5b18d4f6"
    SiteSetting.captchala_app_secret = "test_secret_pass_c41e8b0d27a95f3e"
  end

  describe "server token" do
    it "issues a server token without sending a client IP" do
      stub =
        stub_request(:post, issue_url)
          .with { |req| !JSON.parse(req.body).key?("client_ip") }
          .to_return(status: 200, body: { code: 0, data: { server_token: "sct_test_x" } }.to_json)
      post "/captchala/server-token.json", params: { action_name: "login" }
      expect(response.status).to eq(200)
      expect(response.parsed_body["server_token"]).to eq("sct_test_x")
      expect(stub).to have_been_requested.once
    end

    it "rejects unknown actions" do
      post "/captchala/server-token.json", params: { action_name: "nope" }
      expect(response.status).to eq(400)
    end
  end

  describe "login" do
    fab!(:user) { Fabricate(:user, password: "supersecurepassword1").tap(&:activate) }

    it "refuses a login without a token" do
      post "/session.json", params: { login: user.username, password: "supersecurepassword1" }
      expect(response.parsed_body["error"]).to eq("Please complete the CAPTCHA.")
      expect(session[:current_user_id]).to be_nil
    end

    it "refuses a login with a rejected token" do
      stub_validate(valid: false, error: "test_always_fail")
      post "/session.json",
           params: {
             login: user.username,
             password: "supersecurepassword1",
             captchala_token: "pt_test_x",
           }
      expect(response.parsed_body["error"]).to include("did not pass")
      expect(session[:current_user_id]).to be_nil
    end

    it "logs in with a valid token, validating it once without a client IP" do
      stub = stub_validate(valid: true)
      post "/session.json",
           params: {
             login: user.username,
             password: "supersecurepassword1",
             captchala_token: "pt_test_x",
           }
      expect(response.status).to eq(200), response.body
      expect(session[:current_user_id]).to eq(user.id), response.body
      expect(
        a_request(:post, validate_url).with { |req| !JSON.parse(req.body).key?("client_ip") },
      ).to have_been_made.once
    end

    it "refuses a real token solved for another action" do
      stub_validate(valid: true, action: "register", test: false)
      post "/session.json",
           params: {
             login: user.username,
             password: "supersecurepassword1",
             captchala_token: "pt_x",
           }
      expect(session[:current_user_id]).to be_nil
    end

    it "refuses a client-only token while the API is reachable" do
      stub_request(:post, validate_url).to_return(status: 200, body: { code: 0 }.to_json)
      post "/session.json",
           params: {
             login: user.username,
             password: "supersecurepassword1",
             captchala_token: "client_abc",
           }
      expect(session[:current_user_id]).to be_nil
    end
  end

  describe "signup" do
    let(:params) do
      {
        email: "new@example.com",
        username: "newuser",
        password: "Supersecurepassword1!",
        password_confirmation: "Supersecurepassword1!",
      }
    end

    before do
      get "/session/hp.json"
      json = response.parsed_body
      params[:password_confirmation] = json["value"]
      params[:challenge] = json["challenge"].reverse
    end

    it "refuses a signup without a token" do
      post "/u.json", params: params
      expect(response.parsed_body["success"]).to eq(false)
      expect(User.find_by(username: "newuser")).to be_nil
    end

    it "creates the account with a valid token" do
      stub_validate(valid: true)
      post "/u.json", params: params.merge(captchala_token: "pt_test_x")
      expect(response.parsed_body["success"]).to eq(true)
      expect(User.find_by(username: "newuser")).to be_present
    end
  end

  describe "forgot password" do
    fab!(:user)

    it "refuses without a token" do
      post "/session/forgot_password.json", params: { login: user.email }
      expect(response.status).to eq(422)
    end

    it "accepts a valid token" do
      stub_validate(valid: true)
      post "/session/forgot_password.json", params: { login: user.email, captchala_token: "pt_test_x" }
      expect(response.status).to eq(200), response.body
    end
  end

  describe "email login code" do
    fab!(:user) { Fabricate(:user).tap(&:activate) }

    before { SiteSetting.enable_local_logins_via_code = true }

    def code_params(extra = {})
      get "/session/hp.json"
      json = response.parsed_body
      { password_confirmation: json["value"], challenge: json["challenge"].reverse }.merge(extra)
    end

    it "refuses to send a code without a token" do
      post "/session/login-code.json", params: code_params(email: user.email)
      expect(response.parsed_body["success"]).to eq(false)
      expect(response.parsed_body["message"]).to eq("Please complete the CAPTCHA.")
      expect(EmailLoginCode.for_email(user.email).count).to eq(0)
      expect(a_request(:post, validate_url)).not_to have_been_made
    end

    it "refuses to send a code with a rejected token" do
      stub_validate(valid: false, error: "test_always_fail")
      post "/session/login-code.json",
           params: code_params(email: user.email, captchala_token: "pt_test_x")
      expect(response.parsed_body["message"]).to include("did not pass")
      expect(EmailLoginCode.for_email(user.email).count).to eq(0)
    end

    it "sends a code with a valid token, validating it once" do
      stub_validate(valid: true)
      post "/session/login-code.json",
           params: code_params(email: user.email, captchala_token: "pt_test_x")
      expect(response.parsed_body["success"]).to eq("OK"), response.body
      expect(EmailLoginCode.for_email(user.email).count).to eq(1)
      expect(a_request(:post, validate_url)).to have_been_made.once
    end

    it "expects the register action for a signup code" do
      stub_validate(valid: true, action: "login", test: false)
      post "/session/login-code.json",
           params: code_params(email: "new@example.com", signup: true, captchala_token: "pt_x")
      expect(response.parsed_body["message"]).to include("different form")
      expect(EmailLoginCode.for_email("new@example.com").count).to eq(0)

      stub_validate(valid: true, action: "register", test: false)
      post "/session/login-code.json",
           params: code_params(email: "new@example.com", signup: true, captchala_token: "pt_y")
      expect(response.parsed_body["success"]).to eq("OK"), response.body
    end

    it "expects the register action for an invite code" do
      stub_validate(valid: true, action: "login", test: false)
      post "/session/login-code.json",
           params: code_params(invite_key: "abc", captchala_token: "pt_x")
      expect(response.parsed_body["message"]).to include("different form")
    end

    it "verifies a mailed code without a second token" do
      stub_validate(valid: true)
      post "/session/login-code.json",
           params: code_params(email: user.email, captchala_token: "pt_test_x")
      # The mailed code is stored hashed; give the record a known code.
      EmailLoginCode
        .for_email(user.email)
        .last
        .update_columns(code_hash: EmailLoginCode.hash_code("123456"))

      post "/session/login-code/verify.json", params: { email: user.email, code: "123456" }
      expect(response.status).to eq(200), response.body
      expect(session[:current_user_id]).to eq(user.id), response.body
      expect(a_request(:post, validate_url)).to have_been_made.once
    end

    it "does not check the code request when its toggle is off" do
      SiteSetting.captchala_protect_login_code = false
      post "/session/login-code.json", params: code_params(email: user.email)
      expect(EmailLoginCode.for_email(user.email).count).to eq(1)
      expect(a_request(:post, validate_url)).not_to have_been_made
    end
  end

  describe "live API with the public test keys", if: ENV["CAPTCHALA_LIVE"] == "1" do
    before { WebMock.allow_net_connect! }
    after { WebMock.disable_net_connect! }

    it "issues sct_test_ tokens and rejects tokens with the always-fail key" do
      expect(DiscourseCaptchala::Client.issue_server_token("login")[:token]).to start_with("sct_test_")
      SiteSetting.captchala_app_key = "test_fail_2d9e6b4a0c7f1835"
      SiteSetting.captchala_app_secret = "test_secret_fail_9b5f03e7d1a46c28"
      expect(DiscourseCaptchala::Client.issue_server_token("login")[:token]).to start_with("sct_test_")
      result = DiscourseCaptchala::Client.validate("pt_test_x")
      expect(result[:valid]).to eq(false)
      expect(result[:error]).to eq("test_always_fail")
      expect(DiscourseCaptchala::Client.validate("client_abc")[:valid]).to eq(false)
    end
  end
end
