import $ from "jquery";
import { ajax } from "discourse/lib/ajax";
import { withPluginApi } from "discourse/lib/plugin-api";
import { i18n } from "discourse-i18n";

/*
 * discourse-captchala: browser side.
 *
 * When the visitor submits a protected form, a CaptchaLa challenge opens
 * (popup) with a fresh one-time server token. On success the form is
 * submitted again and the pass token travels with the request as
 * `captchala_token`. The server validates it on every protected request.
 *
 * Email-code login: the challenge runs each time a code is requested (send
 * and resend), through Discourse's "request-login-code" behavior hook.
 */

const LOADER_URL = "https://cdn.captcha-cdn.net/captchala-loader.js";
const TOKEN_PARAM = "captchala_token";

// Protected requests: [method, path regexp, setting]
const REQUESTS = [
  ["POST", /^\/u(\.json)?$/, "captchala_protect_signup"],
  ["POST", /^\/session(\.json)?$/, "captchala_protect_login"],
  ["POST", /^\/session\/login-code(\.json)?$/, "captchala_protect_login_code"],
  [
    "POST",
    /^\/session\/forgot_password(\.json)?$/,
    "captchala_protect_password_reset",
  ],
  ["PUT", /^\/invites\/show\/[^/]+(\.json)?$/, "captchala_protect_invite"],
];

// Submit triggers: [selector, action, setting]
// Buttons first: the signup form shares the id "login-form".
const TRIGGERS = [
  // Resending a password-reset code posts to forgot_password directly.
  [
    ".forgot-password-modal .code-login-form__resend",
    "lost_password",
    "captchala_protect_password_reset",
  ],
  ["#login-button", "login", "captchala_protect_login"],
  [".signup-page-cta__signup", "register", "captchala_protect_signup"],
  [
    "form:has(#login-account-password)",
    "login",
    "captchala_protect_login",
  ],
  ["form:has(#new-account-email)", "register", "captchala_protect_signup"],
  [
    ".forgot-password-reset",
    "lost_password",
    "captchala_protect_password_reset",
  ],
  [".invitation-cta__accept", "register", "captchala_protect_invite"],
];

let sdkPromise = null;

function loadSdk() {
  if (window.Captchala?.init) {
    return Promise.resolve(window.Captchala);
  }
  if (sdkPromise) {
    return sdkPromise;
  }
  sdkPromise = new Promise((resolve, reject) => {
    const boot = () => {
      if (typeof window.loadCaptchala !== "function") {
        reject(new Error("captchala_unavailable"));
        return;
      }
      window.loadCaptchala(() =>
        window.Captchala?.init
          ? resolve(window.Captchala)
          : reject(new Error("captchala_unavailable"))
      );
    };
    if (typeof window.loadCaptchala === "function") {
      boot();
      return;
    }
    const s = document.createElement("script");
    s.src = LOADER_URL;
    s.async = true;
    s.onload = boot;
    s.onerror = () => reject(new Error("captchala_unavailable"));
    document.head.appendChild(s);
  }).catch((e) => {
    sdkPromise = null;
    throw e;
  });
  return sdkPromise;
}

function runChallenge(appKey, serverToken, action, lang) {
  return loadSdk().then(
    (Captchala) =>
      new Promise((resolve, reject) => {
        const host = document.createElement("div");
        host.style.display = "none";
        document.body.appendChild(host);
        let settled = false;
        let inst = null;
        const finish = (err, token) => {
          if (settled) {
            return;
          }
          settled = true;
          setTimeout(() => {
            try {
              inst?.destroy();
            } catch {
              // ignore
            }
            host.remove();
          }, 0);
          if (err) {
            reject(err);
          } else {
            resolve(token);
          }
        };
        const cfg = { appKey, serverToken, action, product: "popup" };
        if (lang) {
          cfg.lang = lang;
        }
        inst = Captchala.init(cfg)
          .onReady(() => inst.showCaptcha())
          .onSuccess((res) =>
            res?.token ? finish(null, res.token) : finish(new Error("no_token"))
          )
          .onError((err) => {
            const raw =
              typeof err === "string" ? err : String(err?.message || err || "");
            const m = raw.match(/\(([a-z_]+)\)\s*$/);
            finish(new Error(m ? m[1] : raw || "captchala_error"));
          })
          .onClose(() => finish(new Error("cancelled")));
        inst.appendTo(host);
      })
  );
}

function requestPath(url) {
  try {
    return new URL(url, window.location.origin).pathname;
  } catch {
    return "";
  }
}

export default {
  name: "discourse-captchala-init",

  initialize(container) {
    const siteSettings = container.lookup("service:site-settings");
    if (!siteSettings.captchala_enabled || !siteSettings.captchala_app_key) {
      return;
    }
    const dialog = container.lookup("service:dialog");
    const enabled = (setting) => !!siteSettings[setting];
    const basePath = (window.Discourse?.BaseUri || "").replace(/\/$/, "");
    const stripBase = (path) =>
      basePath && path.startsWith(basePath + "/")
        ? path.slice(basePath.length)
        : path;

    // Pass tokens waiting for their request, by setting.
    const ready = {};
    let busy = false;

    // Attach the pass token to the protected request it was solved for.
    // Discourse sends these requests through jQuery.ajax, so a prefilter is
    // the one place that sees all of them.
    // eslint-disable-next-line ember/no-jquery
    $.ajaxPrefilter((options) => {
      const method = String(
        options.type || options.method || "GET"
      ).toUpperCase();
      const path = stripBase(requestPath(options.url));
      const rule = REQUESTS.find(
        ([m, re, setting]) => m === method && re.test(path) && enabled(setting)
      );
      if (!rule) {
        return;
      }
      const setting = rule[2];
      const token = ready[setting] || "";
      delete ready[setting];
      if (options.data instanceof FormData) {
        options.data.set(TOKEN_PARAM, token);
        return;
      }
      if (options.data && typeof options.data === "object") {
        options.data[TOKEN_PARAM] = token;
        return;
      }
      if (typeof options.data === "string" && /^\s*\{/.test(options.data)) {
        try {
          const body = JSON.parse(options.data);
          body[TOKEN_PARAM] = token;
          options.data = JSON.stringify(body);
          return;
        } catch {
          // fall through to form encoding
        }
      }
      const pair = `${TOKEN_PARAM}=${encodeURIComponent(token)}`;
      options.data = options.data ? `${options.data}&${pair}` : pair;
    });

    const findTrigger = (target) => {
      if (!target?.closest) {
        return null;
      }
      for (const [selector, action, setting] of TRIGGERS) {
        const el = target.closest(selector);
        if (el && enabled(setting)) {
          return { el, action, setting };
        }
      }
      return null;
    };

    // Server token, then the challenge; resolves with the pass token.
    const solve = (action) =>
      ajax("/captchala/server-token", {
        type: "POST",
        data: { action_name: action },
      }).then((res) =>
        runChallenge(
          siteSettings.captchala_app_key,
          res.server_token,
          action,
          siteSettings.captchala_lang
        )
      );

    const errorMessage = (err) =>
      i18n(
        err?.jqXHR || err?.message === "captchala_unavailable"
          ? "discourse_captchala.unavailable"
          : "discourse_captchala.error"
      );

    const challengeThen = (action, setting, resubmit) => {
      busy = true;
      solve(action)
        .then((token) => {
          busy = false;
          ready[setting] = token;
          resubmit();
        })
        .catch((err) => {
          busy = false;
          if (err?.message !== "cancelled") {
            dialog.alert(errorMessage(err));
          }
        });
    };

    // Capture phase: runs before the form's own handlers.
    const intercept = (event) => {
      const hit = findTrigger(event.target);
      if (!hit || ready[hit.setting]) {
        return;
      }
      const isForm = hit.el.tagName === "FORM";
      if ((event.type === "submit") !== isForm) {
        return;
      }
      event.preventDefault();
      event.stopImmediatePropagation();
      if (busy) {
        return;
      }
      const el = hit.el;
      challengeThen(hit.action, hit.setting, () => {
        if (isForm) {
          el.requestSubmit();
        } else {
          el.click();
        }
      });
    };

    document.addEventListener("click", intercept, true);
    document.addEventListener("submit", intercept, true);

    withPluginApi((api) => {
      // Email-code login and signup: solve before each code request. A
      // failure stays on the email step with the message under the field.
      if (
        siteSettings.enable_local_logins_via_code &&
        enabled("captchala_protect_login_code")
      ) {
        api.registerBehaviorTransformer(
          "request-login-code",
          ({ next, context }) => {
            const action =
              context?.isInvite || context?.context === "signup"
                ? "register"
                : "login";
            return solve(action).then(
              (token) => {
                ready.captchala_protect_login_code = token;
                return next();
              },
              (err) => ({
                error:
                  err?.message === "cancelled"
                    ? i18n("discourse_captchala.not_completed")
                    : errorMessage(err),
              })
            );
          }
        );
      }

      // Preload the SDK on the pages that carry a protected form.
      api.onPageChange((url) => {
        if (/^\/(login|signup|invites)/.test(stripBase(requestPath(url)))) {
          loadSdk().catch(() => {});
        }
      });
    });
  },
};
