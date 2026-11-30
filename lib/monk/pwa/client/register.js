// Monk::Pwa: registers the app's service worker, /sw.js, for the whole
// site. Loaded by the layout's <%= monk_head %> when config/pwa.rb has run.
// No JS API, like Monk::Live: what happens is reported as `monk-pwa:*`
// events on `document`:
//   monk-pwa:registered  { scope }
//   monk-pwa:unsupported { reason: "no-service-worker" | "insecure" }
//   monk-pwa:failed      { message }
//   monk-pwa:own-session { status }
//   monk-pwa:installable {}   the browser offered to install the app
//   monk-pwa:installed   {}
//   monk-pwa:elsewhere   { reason }   another browser is offered (below)
//   monk-pwa:open-browser { target: "chrome" | "safari" }   its link tapped
//
// And where it runs, on <html>, for CSS to show the right thing:
//   data-pwa-standalone  "true" in the installed app, "false" in a tab
//   data-pwa-platform    "ios", "android" or "other"
//   data-pwa-installable present once the browser offered to install
//   data-pwa-in-app      present in a chat or social app's built-in browser
//   data-pwa-elsewhere   why to offer another browser, one that installs:
//                        "in-app", "no-push" or "browser" (platform.js)
//   data-pwa-browser     on iOS, which browser, for the sheet's wording
// <%= monk_install %>'s banner is shown on iOS, or on Android once
// installable, and never in the app, on a desktop, nor where another
// browser is offered; its button opens the browser's prompt, or on iOS the
// sheet saying how to Add to Home Screen, worded for this browser.
// <%= monk_open_in_browser %>'s banner is shown where data-pwa-elsewhere
// is set, unless "Not now" was tapped in the last 7 days: its link opens
// the same page in Chrome (Android) or Safari (iOS), and Copy link copies
// it for a browser that ignores the link.
//
// updateViaCache: "none" makes the browser check /sw.js itself on every
// navigation, never from its HTTP cache, so an edited worker is picked up
// on the next page load.
//
// With auth, the installed app on an iPhone also asks once for its own
// session (Monk::Auth's own_session!, at the meta's URL): Add to Home
// Screen copies Safari's cookies, so the app starts with Safari's very
// session, and logging out in one would end both.

import { platform, inApp, showInstall, elsewhere, openUrl, iosBrowser, shareStep } from "./platform.js";

const emit = (name, detail = {}) => document.dispatchEvent(new CustomEvent(`monk-pwa:${name}`, { detail }));

const root = document.documentElement;
root.dataset.pwaStandalone = String(standalone());
root.dataset.pwaPlatform = platform(navigator.userAgent, navigator.maxTouchPoints);
if (inApp(navigator.userAgent)) root.dataset.pwaInApp = "";
if (root.dataset.pwaPlatform === "ios") root.dataset.pwaBrowser = iosBrowser(navigator.userAgent);
const reason = elsewhere({
  platform: root.dataset.pwaPlatform,
  userAgent: navigator.userAgent,
  brands: navigator.userAgentData?.brands?.map((entry) => entry.brand) ?? null,
  brave: "brave" in navigator,
  pushManager: "PushManager" in window,
  standalone: standalone(),
});
if (reason) root.dataset.pwaElsewhere = reason;

const DISMISSED = "monk-pwa:elsewhere-dismissed";
const DISMISS_FOR = 7 * 24 * 60 * 60 * 1000;

// Chrome's own install prompt, kept for the banner's button.
let installPrompt = null;
addEventListener("beforeinstallprompt", (event) => {
  event.preventDefault();
  installPrompt = event;
  root.dataset.pwaInstallable = "";
  showBanners();
  emit("installable");
});
addEventListener("appinstalled", () => {
  installPrompt = null;
  delete root.dataset.pwaInstallable;
  showBanners();
  emit("installed");
});
document.addEventListener("click", (event) => {
  const button = event.target.closest("[data-monk-install]");
  if (button) install(button);

  const open = event.target.closest("[data-monk-open-browser]");
  if (open) emit("open-browser", { target: open.dataset.monkOpenBrowser === "ios" ? "safari" : "chrome" });

  const copy = event.target.closest("[data-monk-copy-link]");
  if (copy) copyLink(copy);

  if (event.target.closest("[data-monk-open-browser-dismiss]")) {
    try {
      localStorage.setItem(DISMISSED, String(Date.now()));
    } catch {
      // no localStorage (some built-in browsers): hidden for this page only
    }
    document.querySelectorAll("[data-monk-open-browser-banner]").forEach((banner) => { banner.hidden = true; });
  }
});
showBanners();
showElsewhere();

ownSession();

if (!window.isSecureContext) {
  // Service workers need https, or localhost: a phone opening the dev
  // server at http://192.168.x.x gets none.
  console.warn("monk-pwa: not a secure context (https or localhost), so no service worker");
  emit("unsupported", { reason: "insecure" });
} else if (!("serviceWorker" in navigator)) {
  emit("unsupported", { reason: "no-service-worker" });
} else {
  navigator.serviceWorker
    .register("/sw.js", { scope: "/", updateViaCache: "none" })
    .then((registration) => {
      emit("registered", { scope: registration.scope });
      if (standalone()) tellWorkerThisIsTheApp();
    })
    .catch((error) => {
      console.warn("monk-pwa: registering /sw.js failed", error);
      emit("failed", { message: String(error?.message ?? error) });
    });
}

// Running as the installed app, not in a browser tab. The worker can't
// tell them apart, so a page in the app says so: sw.js then brings a
// notification's click to the app, not to a tab left open from before.
function standalone() {
  const modes = ["standalone", "fullscreen", "minimal-ui", "window-controls-overlay"];
  return navigator.standalone === true || modes.some((mode) => matchMedia(`(display-mode: ${mode})`).matches);
}

// navigator.standalone is iOS's alone: Android's installed app shares
// Chrome's cookies, so it has nothing to split. Remembered once the
// server answered (a 401 or 404 too: no session, or no route, to split),
// so a first launch offline tries again on the next one.
function ownSession() {
  const DONE = "monk-pwa:own-session";
  const url = document.querySelector('meta[name="monk-auth-own-url"]')?.content;
  if (!url || navigator.standalone !== true) return;
  try {
    if (localStorage.getItem(DONE) === "1") return;
  } catch {
    return; // no localStorage: it would ask on every launch
  }

  const csrf = document.cookie.split("; ").find((pair) => pair.startsWith("csrf_token="))?.slice("csrf_token=".length);
  fetch(url, { method: "POST", credentials: "same-origin", headers: csrf ? { "x-csrf-token": csrf } : {} })
    .then((response) => {
      if (!response.ok && response.status !== 401 && response.status !== 404) return;
      localStorage.setItem(DONE, "1");
      emit("own-session", { status: response.status });
    })
    .catch((error) => console.warn("monk-pwa: asking for the app's own session failed", error));
}

function showBanners() {
  const show = showInstall({
    platform: root.dataset.pwaPlatform,
    standalone: root.dataset.pwaStandalone === "true",
    installable: installPrompt !== null,
    elsewhere: root.dataset.pwaElsewhere ?? null,
  });
  document.querySelectorAll("[data-monk-install-banner]").forEach((banner) => {
    banner.hidden = !show;
    // The sheet's Share step, and on iOS outside Safari the line saying to
    // sign in inside the app if it asks (an install there may not bring
    // Safari's session along).
    const step = shareStep(root.dataset.pwaBrowser);
    banner.querySelectorAll("[data-monk-install-share]").forEach((item) => {
      item.hidden = item.dataset.monkInstallShare !== step;
    });
    banner.querySelectorAll("[data-monk-install-signin]").forEach((item) => {
      item.hidden = root.dataset.pwaBrowser === "safari";
    });
  });
}

// <%= monk_open_in_browser %>'s banner: the text for this platform and
// reason, the link for this platform with its href (a real link, so a tap
// is the gesture a Chromium browser wants before following intent://).
function showElsewhere() {
  const banners = document.querySelectorAll("[data-monk-open-browser-banner]");
  if (banners.length === 0 || !reason) return;
  emit("elsewhere", { reason });
  if (dismissedRecently()) return;

  const which = root.dataset.pwaPlatform;
  const href = openUrl({ platform: which, location });
  banners.forEach((banner) => {
    banner.querySelectorAll("[data-monk-open-browser-text]").forEach((text) => {
      text.hidden = text.dataset.monkOpenBrowserText !== `${which}-${reason}`;
    });
    banner.querySelectorAll("[data-monk-open-browser]").forEach((link) => {
      link.hidden = link.dataset.monkOpenBrowser !== which;
      if (!link.hidden) link.href = href;
    });
    banner.querySelectorAll("[data-monk-open-browser-ios]").forEach((line) => { line.hidden = which !== "ios"; });
    banner.querySelectorAll("[data-monk-copy-link]").forEach((copy) => { copy.hidden = !navigator.clipboard; });
    banner.hidden = false;
  });
}

function dismissedRecently() {
  try {
    const at = Number(localStorage.getItem(DISMISSED));
    return at > 0 && Date.now() - at < DISMISS_FOR;
  } catch {
    return false;
  }
}

// "Copied" for 2 s on the button, then its own text again.
function copyLink(button) {
  if (button.dataset.monkCopying !== undefined) return; // still saying "Copied"
  navigator.clipboard
    .writeText(location.href)
    .then(() => {
      const text = button.textContent;
      button.dataset.monkCopying = "";
      button.textContent = button.dataset.monkCopied || text;
      setTimeout(() => {
        button.textContent = text;
        delete button.dataset.monkCopying;
      }, 2000);
    })
    .catch((error) => console.warn("monk-pwa: copying the link failed", error));
}

// On iOS always the sheet: Add to Home Screen is the only way there.
function install(button) {
  if (installPrompt && root.dataset.pwaPlatform !== "ios") {
    const prompt = installPrompt;
    installPrompt = null;
    prompt.prompt();
    showBanners(); // Chrome's prompt is good for one go
    return;
  }
  const banner = button.closest("[data-monk-install-banner]");
  (banner ?? document).querySelector("[data-monk-install-sheet]")?.showModal();
}

function tellWorkerThisIsTheApp() {
  navigator.serviceWorker.ready
    .then((registration) => registration.active?.postMessage({ monkPwa: { standalone: true } }))
    .catch((error) => console.warn("monk-pwa: telling /sw.js this is the app failed", error));
}
