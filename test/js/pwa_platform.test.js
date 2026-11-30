import { test } from "node:test";
import assert from "node:assert/strict";
import { platform, inApp, showInstall, androidInstaller, elsewhere, openUrl, iosBrowser, shareStep } from "../../lib/monk/pwa/client/platform.js";

const UA = {
  iphone: "Mozilla/5.0 (iPhone; CPU iPhone OS 26_6 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.6 Mobile/15E148 Safari/604.1",
  ipad: "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.6 Safari/605.1.15",
  android: "Mozilla/5.0 (Linux; Android 15; Pixel 9) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/157.0.0.0 Mobile Safari/537.36",
  desktop: "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/157.0.0.0 Safari/537.36",
  instagram: "Mozilla/5.0 (iPhone; CPU iPhone OS 26_6 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148 Instagram 380.0.0.0.0 (iPhone16,2; iOS 26_6; en_US)",
  facebook: "Mozilla/5.0 (iPhone; CPU iPhone OS 26_6 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148 [FBAN/FBIOS;FBAV/500.0.0.0]",
  line: "Mozilla/5.0 (Linux; Android 15; Pixel 9) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/157.0.0.0 Mobile Safari/537.36 Line/14.0.0",
};

// Android: Brave sends Chrome's user agent, as do other forks.
const ANDROID = {
  chrome: UA.android,
  samsung: "Mozilla/5.0 (Linux; Android 15; SM-S931B) AppleWebKit/537.36 (KHTML, like Gecko) SamsungBrowser/29.0 Chrome/136.0.0.0 Mobile Safari/537.36",
  duckduckgo: "Mozilla/5.0 (Linux; Android 15; Pixel 9 Build/AP3A; wv) AppleWebKit/537.36 (KHTML, like Gecko) Version/4.0 Chrome/157.0.0.0 Mobile DuckDuckGo/5 Safari/537.36",
  firefox: "Mozilla/5.0 (Android 15; Mobile; rv:146.0) Gecko/146.0 Firefox/146.0",
  edge: "Mozilla/5.0 (Linux; Android 15; Pixel 9) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/157.0.0.0 Mobile Safari/537.36 EdgA/157.0.0.0",
  opera: "Mozilla/5.0 (Linux; Android 15; Pixel 9) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/157.0.0.0 Mobile Safari/537.36 OPR/90.0.0.0",
  webview: "Mozilla/5.0 (Linux; Android 15; Pixel 9 Build/AP3A; wv) AppleWebKit/537.36 (KHTML, like Gecko) Version/4.0 Chrome/157.0.0.0 Mobile Safari/537.36",
  instagram: "Mozilla/5.0 (Linux; Android 15; Pixel 9 Build/AP3A; wv) AppleWebKit/537.36 (KHTML, like Gecko) Version/4.0 Chrome/157.0.0.0 Mobile Safari/537.36 Instagram 380.0.0.0.0 Android (35/15; 420dpi; 1080x2424; Google; Pixel 9; tokay; tokay; en_US; 700000000)",
  telegram: "Mozilla/5.0 (Linux; Android 15; Pixel 9 Build/AP3A; wv) AppleWebKit/537.36 (KHTML, like Gecko) Version/4.0 Chrome/157.0.0.0 Mobile Safari/537.36 Telegram-Android/11.5.0 (Google Pixel 9; Android 15; SDK 35; AVERAGE)",
};

// navigator.userAgentData's brand names.
const BRANDS = {
  chrome: ["Chromium", "Google Chrome", "Not_A Brand"],
  samsung: ["Chromium", "Samsung Internet", "Not.A/Brand"],
  brave: ["Brave", "Chromium", "Not_A Brand"],
  edge: ["Microsoft Edge", "Chromium", "Not_A Brand"],
  webview: ["Android WebView", "Chromium", "Not_A Brand"],
  fork: ["Chromium", "Not_A Brand"],
};

const IOS = {
  safari: UA.iphone,
  chrome: "Mozilla/5.0 (iPhone; CPU iPhone OS 26_6 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) CriOS/157.0.0.0 Mobile/15E148 Safari/604.1",
  firefox: "Mozilla/5.0 (iPhone; CPU iPhone OS 26_6 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) FxiOS/146.0 Mobile/15E148 Safari/605.1.15",
  edge: "Mozilla/5.0 (iPhone; CPU iPhone OS 26_6 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 EdgiOS/142.0.0.0 Mobile/15E148 Safari/605.1.15",
  duckduckgo: "Mozilla/5.0 (iPhone; CPU iPhone OS 26_6 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.6 Mobile/15E148 DuckDuckGo/7 Safari/605.1.15",
  instagram: UA.instagram,
};

test("platform: iOS, iPadOS posing as a Mac, Android, anything else", () => {
  assert.equal(platform(UA.iphone, 5), "ios");
  assert.equal(platform(UA.ipad, 5), "ios");
  assert.equal(platform(UA.ipad, 0), "other", "a real Mac has no touch screen");
  assert.equal(platform(UA.android, 5), "android");
  assert.equal(platform(UA.desktop, 0), "other");
});

test("inApp: a social app's built-in browser, not the real one", () => {
  assert.ok(inApp(UA.instagram));
  assert.ok(inApp(UA.facebook));
  assert.ok(inApp(UA.line));
  assert.ok(!inApp(UA.iphone));
  assert.ok(!inApp(UA.android));
  assert.ok(!inApp("Mozilla/5.0 (X11; Linux x86_64) Gecko/20100101 Firefox/140.0 Online/1.0"), "no false Line/ match");
});

test("showInstall: iOS, or Android once Chrome offered its prompt, never in the app or on a desktop", () => {
  assert.equal(showInstall({ platform: "ios", standalone: false, installable: false }), true);
  assert.equal(showInstall({ platform: "ios", standalone: true, installable: false }), false);
  assert.equal(showInstall({ platform: "android", standalone: false, installable: false }), false);
  assert.equal(showInstall({ platform: "android", standalone: false, installable: true }), true);
  assert.equal(showInstall({ platform: "other", standalone: false, installable: false }), false);
  assert.equal(showInstall({ platform: "other", standalone: false, installable: true }), false);
  assert.equal(showInstall({ platform: "android", standalone: true, installable: true }), false);
});

test("androidInstaller with brands: only Google Chrome and Samsung Internet, whatever the user agent", () => {
  assert.equal(androidInstaller(ANDROID.chrome, { brands: BRANDS.chrome }), "chrome");
  assert.equal(androidInstaller(ANDROID.samsung, { brands: BRANDS.samsung }), "samsung");
  assert.equal(androidInstaller(ANDROID.chrome, { brands: BRANDS.brave }), null, "Brave, with Chrome's user agent");
  assert.equal(androidInstaller(ANDROID.chrome, { brands: BRANDS.fork }), null, "a fork we don't know isn't Chrome");
  assert.equal(androidInstaller(ANDROID.edge, { brands: BRANDS.edge }), null);
  assert.equal(androidInstaller(ANDROID.webview, { brands: BRANDS.webview }), null);
  assert.equal(androidInstaller(ANDROID.chrome, { brands: [] }), null, "brands that name nothing");
});

test("androidInstaller without brands: the user agent, minus the look-alikes we know", () => {
  assert.equal(androidInstaller(ANDROID.chrome), "chrome");
  assert.equal(androidInstaller(ANDROID.samsung), "samsung");
  assert.equal(androidInstaller(ANDROID.chrome, { brave: true }), null, "Brave: Chrome's user agent plus navigator.brave");
  for (const name of ["duckduckgo", "firefox", "edge", "opera", "webview", "instagram", "telegram"]) {
    assert.equal(androidInstaller(ANDROID[name]), null, name);
  }
});

test("elsewhere on Android: anything but Chrome and Samsung Internet, and why", () => {
  const android = (userAgent, options = {}) => elsewhere({ platform: "android", userAgent, ...options });

  assert.equal(android(ANDROID.chrome, { brands: BRANDS.chrome }), null);
  assert.equal(android(ANDROID.chrome), null);
  assert.equal(android(ANDROID.samsung, { brands: BRANDS.samsung }), null);
  assert.equal(android(ANDROID.chrome, { brands: BRANDS.brave }), "browser");
  assert.equal(android(ANDROID.chrome, { brave: true }), "browser");
  assert.equal(android(ANDROID.chrome, { brands: BRANDS.fork }), "browser");
  assert.equal(android(ANDROID.firefox), "browser");
  assert.equal(android(ANDROID.edge, { brands: BRANDS.edge }), "browser");
  assert.equal(android(ANDROID.opera), "browser");
  assert.equal(android(ANDROID.duckduckgo, { pushManager: false }), "no-push");
  assert.equal(android(ANDROID.webview, { brands: BRANDS.webview, pushManager: false }), "no-push");
  assert.equal(android(ANDROID.instagram, { brands: BRANDS.webview, pushManager: false }), "in-app",
               "a built-in browser has no Push API either: in-app first");
  assert.equal(android(ANDROID.telegram, { pushManager: false }), "in-app");
  assert.equal(android(ANDROID.chrome, { brands: BRANDS.brave, standalone: true }), null, "never in the installed app");
});

test("elsewhere on iOS: a built-in browser, or Brave; any other browser can add the app", () => {
  const ios = (userAgent, options = {}) => elsewhere({ platform: "ios", userAgent, ...options });

  assert.equal(ios(IOS.instagram), "in-app");
  assert.equal(ios(UA.facebook), "in-app");
  assert.equal(ios(IOS.safari, { brave: true }), "browser");
  for (const name of ["safari", "chrome", "firefox", "edge", "duckduckgo"]) {
    assert.equal(ios(IOS[name], { pushManager: false }), null, name);
  }
  assert.equal(ios(IOS.instagram, { standalone: true }), null);
});

test("elsewhere on a desktop: never", () => {
  assert.equal(elsewhere({ platform: "other", userAgent: UA.desktop, brands: BRANDS.brave }), null);
});

test("openUrl: the same page in Chrome on Android, in Safari on iOS, without the fragment", () => {
  const location = { host: "app.example:8443", pathname: "/invite/abc", search: "?redirect_to=%2Fchat", hash: "#top" };
  assert.equal(openUrl({ platform: "android", location }),
               "intent://app.example:8443/invite/abc?redirect_to=%2Fchat#Intent;scheme=https;package=com.android.chrome;end");
  assert.equal(openUrl({ platform: "ios", location }), "x-safari-https://app.example:8443/invite/abc?redirect_to=%2Fchat");
  assert.equal(openUrl({ platform: "other", location }), null);
});

test("iosBrowser: where the Share button is", () => {
  assert.equal(iosBrowser(IOS.safari), "safari");
  assert.equal(iosBrowser(UA.ipad), "safari");
  assert.equal(iosBrowser(IOS.chrome), "chrome");
  assert.equal(iosBrowser(IOS.firefox), "firefox");
  assert.equal(iosBrowser(IOS.edge), "edge");
  assert.equal(iosBrowser(IOS.duckduckgo), "duckduckgo");
  assert.equal(iosBrowser(IOS.instagram), "other");
});

test("showInstall: never where the page offers another browser", () => {
  assert.equal(showInstall({ platform: "ios", standalone: false, installable: false, elsewhere: "in-app" }), false);
  assert.equal(showInstall({ platform: "android", standalone: false, installable: true, elsewhere: "browser" }), false);
  assert.equal(showInstall({ platform: "ios", standalone: false, installable: false, elsewhere: null }), true);
});

test("shareStep: Safari's bar, Chrome's address bar, or the menu", () => {
  assert.equal(shareStep("safari"), "safari");
  assert.equal(shareStep("chrome"), "chrome");
  for (const browser of ["firefox", "edge", "duckduckgo", "other"]) assert.equal(shareStep(browser), "menu", browser);
});
