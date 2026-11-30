// What register.js tells the page about where it runs, as pure functions
// (test/js/pwa_platform.test.js).

// iPadOS reports itself as a Mac: a Mac with a touch screen is an iPad.
export function platform(userAgent, maxTouchPoints) {
  if (/iPad|iPhone|iPod/.test(userAgent) || (/Macintosh/.test(userAgent) && maxTouchPoints > 1)) return "ios";
  if (/Android/.test(userAgent)) return "android";
  return "other";
}

// A chat or social app's built-in browser, guessed from its user agent:
// it can't install the app. WhatsApp's, on iOS, can't be told from Safari.
const IN_APP = /Instagram|FBAN|FBAV|FB_IAB|LinkedInApp|\bLine\/|TikTok|musical_ly|BytedanceWebview|Telegram/;

export const inApp = (userAgent) => IN_APP.test(userAgent);

// Android browsers that send Chrome's user agent plus a marker of their
// own, and "; wv)", a WebView inside some other app.
const NOT_CHROME = /EdgA\/|OPR\/|YaBrowser\/|DuckDuckGo\/|Firefox\/|SamsungBrowser\/|; wv\)/;

// On Android, the browser that can install the app as a real one (a
// WebAPK, with web push): "chrome", "samsung", or null for any other.
// `brands` are navigator.userAgentData's brand names, null where there
// are none (an http page, a browser that isn't Chromium). They say which
// browser this is, where the user agent is copied by Brave and the other
// forks: so with brands an unknown browser is never taken for Chrome.
// Without them, the user agent, minus the look-alikes we know.
export function androidInstaller(userAgent, { brands = null, brave = false } = {}) {
  if (brands) {
    if (brands.includes("Google Chrome")) return "chrome";
    if (brands.includes("Samsung Internet")) return "samsung";
    return null;
  }
  if (/SamsungBrowser\//.test(userAgent)) return "samsung";
  if (brave || inApp(userAgent) || NOT_CHROME.test(userAgent)) return null;
  return /Chrome\//.test(userAgent) && /Android/.test(userAgent) ? "chrome" : null;
}

// Why the page should offer another browser, or null: "in-app" (a chat
// app's built-in browser), "no-push" (no Push API: DuckDuckGo, a
// WebView), "browser" (any other that can't install: Brave, Firefox,
// Edge, Opera). On Android anything but Chrome and Samsung Internet, in
// this order, the first that holds: built-in browsers have no Push API
// either. On iOS most browsers can Add to Home Screen, so only a built-in
// browser, and Brave, which can't. Never in the installed app.
export function elsewhere({ platform, userAgent, brands = null, brave = false, pushManager = true, standalone = false }) {
  if (standalone) return null;
  if (platform === "android") {
    if (androidInstaller(userAgent, { brands, brave })) return null;
    if (inApp(userAgent)) return "in-app";
    if (!pushManager) return "no-push";
    return "browser";
  }
  if (platform === "ios") {
    if (inApp(userAgent)) return "in-app";
    if (brave) return "browser";
  }
  return null;
}

// The same page, in Chrome on Android (an intent naming it, not the
// default browser) or in Safari on iOS. The #fragment is dropped: the
// intent's own #Intent;… takes its place.
export function openUrl({ platform, location: { host, pathname, search } }) {
  if (platform === "android") return `intent://${host}${pathname}${search}#Intent;scheme=https;package=com.android.chrome;end`;
  if (platform === "ios") return `x-safari-https://${host}${pathname}${search}`;
  return null;
}

// On iOS, which browser, for the install sheet's wording: where its Share
// button is. Brave's user agent is Safari's.
export function iosBrowser(userAgent) {
  if (inApp(userAgent)) return "other";
  if (/CriOS\//.test(userAgent)) return "chrome";
  if (/FxiOS\//.test(userAgent)) return "firefox";
  if (/EdgiOS\//.test(userAgent)) return "edge";
  if (/DuckDuckGo\//.test(userAgent)) return "duckduckgo";
  if (/Version\/.*Safari\//.test(userAgent)) return "safari";
  return "other";
}

// The install sheet's Share step for an iOS browser: Safari's own bar,
// Chrome's address bar, or the menu (Firefox, Edge, DuckDuckGo, others).
export function shareStep(browser) {
  if (browser === "safari" || browser === "chrome") return browser;
  return "menu";
}

// The install banner: on iOS, where Add to Home Screen is the way (the
// sheet says how), or on Android once Chrome offered its own prompt; never
// in the installed app itself, nor on a desktop, nor where the page offers
// another browser instead (elsewhere).
export const showInstall = ({ platform, standalone, installable, elsewhere = null }) =>
  !standalone && !elsewhere && (platform === "ios" || (platform === "android" && installable));
