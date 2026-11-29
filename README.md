# discourse-captchala

CaptchaLa CAPTCHA protection for Discourse.

Protects these forms by default, each validated on the server:

- **Signup** (action: `register`)
- **Login** (action: `login`)
- **Forgot password** (action: `lost_password`)
- **Invite acceptance** (action: `register`)
- **Email-code login and signup** (action: `login`, or `register` for signup
  and invites), when Discourse's `enable_local_logins_via_code` is on

One toggle each.

## Install

Discourse plugins are loaded via the `plugins/` directory inside the
Discourse install. The standard self-hosted Docker flow is:

1. SSH to your Discourse host and edit `/var/discourse/containers/app.yml`:

   ```yaml
   hooks:
     after_code:
       - exec:
           cd: $home/plugins
           cmd:
             - git clone https://github.com/Captcha-La/discourse-captchala
   ```

2. Rebuild:

   ```sh
   cd /var/discourse
   ./launcher rebuild app
   ```

For a development site running `discourse/discourse` directly, a hot reload
via `bin/rails server` after dropping the folder under `plugins/` is enough.

> Tested against Discourse 2026.12 (`latest`).

## Configure

1. Sign up at <https://dash.captcha.la>, create an app, copy the App Key
   and App Secret.
2. In Discourse: **Admin → Settings → Plugins → CaptchaLa**.
   - **Enable CaptchaLa**: on
   - **App Key** / **App Secret**: paste from dashboard
   - **Protect signup / login / forgot password / invite / login code**: leave on
3. Open your site in an incognito window, go to `/signup`, fill in the form
   and press **Sign Up**: the CaptchaLa challenge opens before the account
   is created.

## Action mapping

| Discourse form | Server-side check | CaptchaLa action |
|---|---|---|
| Signup (`POST /u`) | `users#create` before_action | `register` |
| Login (`POST /session`) | `session#create` before_action | `login` |
| Forgot password (`POST /session/forgot_password`) | `session#forgot_password` before_action | `lost_password` |
| Invite accept (`PUT /invites/show/:id`) | `invites#perform_accept_invitation` before_action | `register` |
| Send email login code (`POST /session/login-code`) | `session#create_login_code` before_action | `login` / `register` |

With email-code login, the challenge runs each time a code is requested
(send and resend). Entering the code (`POST /session/login-code/verify`)
needs no second challenge: a code only exists after a checked request
mailed it to that address. Resending a password-reset code goes through the
forgot-password check.

Requests made with an API key are not challenged.

## How it works

1. When the visitor submits a protected form, the browser asks
   `POST /captchala/server-token` for a one-time server token (`sct_…`). The
   plugin issues it on your server with the App Key and App Secret.
2. The CaptchaLa challenge opens with that server token. On success the form
   is submitted with the pass token as `captchala_token`.
3. The plugin validates the pass token on your server before Discourse
   handles the request. A missing, reused or rejected token is refused with a
   readable message. The App Secret never reaches the browser, and the
   visitor's IP address is not sent to CaptchaLa.

No external gem is needed; see `lib/discourse_captchala/client.rb`.

## Tests

`spec/requests/captchala_spec.rb` covers each protected endpoint with a
stubbed API; set `CAPTCHALA_LIVE=1` to also run the live checks with the
public test keys.

## License

MIT — see `LICENSE`.
