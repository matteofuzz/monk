# Plan: 0.31, installing from any browser

Status: steps 1-6 done (2026-11-30, `main_dev/v_0_31`); step 7, on real
phones, open.

## The problem

A Monk app's link usually reaches a newcomer in a chat app, and opens in
whatever browser that person uses. On Android, only two browsers can
install the app as a real app (a WebAPK: in the launcher, its own window,
web push): **Chrome** and **Samsung Internet**. Everywhere else the person
can use the app but never gets it installed, and often gets no
notifications at all. They need to know, and get to Chrome in one tap.

The first two Android testers of monk_talk both use other browsers: one
uses Brave, one DuckDuckGo (which doesn't allow notifications).

What Monk does today (0.28's install helpers, `docs/guides/pwa.md`):

- `register.js` sets `data-pwa-in-app` for a chat or social app's built-in
  browser (Instagram, Facebook, LinkedIn, Line, TikTok, Telegram).
  `<%= monk_install %>` shows on Android only once the browser fires
  `beforeinstallprompt`.
- Leaving a built-in browser is a recipe in the guide, copied into each
  app's `app.js`. On Android it uses `intent://…#Intent;scheme=https;end`,
  which names no browser, so Android opens the **default** browser. For
  someone whose default is Brave or DuckDuckGo, that lands them back in a
  browser that can't install.
- Nothing helps someone who opened the link straight in Brave, DuckDuckGo
  or Firefox. In Brave the banner may even show: Chromium fires
  `beforeinstallprompt`, but Brave only creates a home-screen shortcut
  that opens inside Brave.

## What the browsers do (researched 2026-11-30)

| Android browser | Installs a real app | Web push |
|---|---|---|
| Chrome | yes (WebAPK) | yes |
| Samsung Internet | yes (its own WebAPK) | yes |
| Brave | no: a shortcut that opens inside Brave ([brave-browser#56133](https://github.com/brave/brave-browser/issues/56133), open since June 2026) | through Google's push service, off by default ("Use Google services for push messaging"); reported failing even with it on |
| DuckDuckGo | no | no: it renders through the system WebView, which has no Push API |
| Firefox | no: a shortcut | yes (Mozilla's push service) |
| A chat app's built-in browser | no | no |

- Only Chrome and Samsung can mint WebAPKs: Google hasn't opened the
  minting server to other browsers
  ([Chromium 40195497](https://issues.chromium.org/issues/40195497),
  [Open Web Advocacy](https://open-web-advocacy.org/blog/google-must-share-the-ability-to-install-web-apps-in-android/)).
- Android 17 adds a browser-neutral installer (the "TWA Installer",
  `WebAppManager.install()`, announced by Google on 2026-11-05). It's
  reported to reach most other devices only around Q2/Q3 2027, and a page
  can't trigger it. Not in this plan: see "Later".
- An `intent://` URL with `package=com.android.chrome` opens the URL in
  Chrome. Chromium-based browsers (Brave included) handle `intent://` from
  a user gesture only ([Chrome's Android intents](https://developer.chrome.com/docs/android/intents)).
  DuckDuckGo has its own handling of `intent:` links; whether it opens
  this one is unverified. Some Samsung phones still show a browser chooser
  even with the package named. `S.browser_fallback_url` takes only
  http(s), and a fallback to the same URL would only reopen the page
  where it already is: no fallback, and the page keeps a "Copy link".
- Chromium-based browsers expose `navigator.userAgentData.brands`
  (client hints, secure contexts only). Chrome lists `"Google Chrome"`,
  Samsung Internet `"Samsung Internet"`, Android WebView `"Android
  WebView"`; Brave, Edge and Opera list their own names. Unlike the user
  agent, which forks copy, it says which browser this *is*.

### iOS

Every iOS browser is WebKit. Since iOS 16.4 a browser *may* offer Add to
Home Screen from its share menu (Apple's API, each browser opts in), and
the app it adds is the same whichever browser added it: a standalone web
app with its own storage, and web push (iOS 16.4+). Since iOS 26 anything
added to the Home Screen opens as a web app by default. So on iOS the
browser matters only for the install step:

| iOS browser | Add to Home Screen as a web app |
|---|---|
| Safari | yes: Share › Add to Home Screen |
| Chrome (`CriOS/`) | yes: Share, in the address bar |
| Edge (`EdgiOS/`), Vivaldi | yes ([Vivaldi's help](https://help.vivaldi.com/ios/ios-browse/web-apps-on-ios/)) |
| Firefox (`FxiOS/`), DuckDuckGo | reported, unconfirmed |
| Brave | no: open requests on Brave's forum ([1](https://community.brave.app/t/add-to-home-screen-as-pwa-standalone-web-app-on-ios/650126), [2](https://community.brave.app/t/brave-ios-pwa-feature/648355.md)); its user agent is Safari's |
| A chat app's built-in browser | no (web push isn't there either) |

- **The session.** Since iOS 17.2 Safari's cookies are copied into the
  app once, at install (checked by monk_talk on iOS 26); 0.28's
  `own_session!` then splits them. Whether a third-party browser's
  install copies *its* cookies is undocumented. If it doesn't, the app
  starts signed out: signing in by code inside the app works, a link
  from the email doesn't (it opens in the default browser). Not a
  blocker; an open check.
- **The default browser.** A link tapped in a chat app opens in the
  default browser, often Chrome, not Safari. `x-safari-https://` opens
  Safari in one tap; Apple doesn't document it, and some apps block it.
- **Today's banner** shows on every iOS browser, Brave included (a dead
  end there), with Safari's wording ("Tap Share, then Add to Home
  Screen"). In Chrome the Share button is in the address bar; in
  Firefox and DuckDuckGo it's in the menu.

## Decisions

1. **Monk ships it, not a recipe.** Every Monk app that wants push on
   Android has this problem. The guide's "Open in browser" recipe becomes
   a helper and client code: apps delete their copy.
2. **An allowlist, not a blocklist.** On Android, the page can install
   only in Chrome or Samsung Internet. Anything else gets the offer to
   switch, including browsers we haven't heard of. A wrong guess costs one
   dismissable banner, never a blocked page.
3. **Telling Chrome from look-alikes.** Brave, Vivaldi, Kiwi and others
   send Chrome's user agent, so the user agent alone can only rule
   browsers out: an unknown fork would pass as Chrome, and the allowlist
   would really be a blocklist. The positive signal is
   `navigator.userAgentData.brands`: it's Chrome when the brands include
   `"Google Chrome"`, Samsung Internet when they include `"Samsung
   Internet"`, and anything else isn't. Only without `userAgentData` (an
   http page, a non-Chromium browser) does it fall back to the user agent:
   Chrome when it has `Chrome/` and `Android`, none of the known markers
   (`EdgA/`, `OPR/`, `YaBrowser/`, `DuckDuckGo/`, `Firefox/`,
   `SamsungBrowser/`, `; wv)` for a WebView, the in-app list), and the
   page has no `navigator.brave`; Samsung Internet: `SamsungBrowser/`. A
   pure function in `platform.js`, tested in Node like `platform()` and
   `inApp()`.
4. **One attribute:** `data-pwa-elsewhere` on `<html>`, set on Android
   when the page isn't in Chrome or Samsung Internet (built-in browsers
   included), and not in the installed app. Its value is why, for the
   text: `"in-app"` (a chat app's built-in browser), `"no-push"` (no
   `PushManager`: DuckDuckGo), `"browser"` (any other: Brave, Firefox,
   Edge, Opera). On iOS it's set in a detected built-in browser
   (`"in-app"`) and in a browser known not to add web apps (`"browser"`:
   Brave, told by `navigator.brave` if Brave sets it on iOS, an open
   check). On iOS the default is the other way round from Android: a
   browser we don't know is assumed able to install, since most can and
   Brave's user agent is Safari's anyway. `data-pwa-in-app` stays, so apps
   that read it keep working.

   On Android the reason is decided in this order, first match wins:
   Chrome, Samsung Internet or the installed app → not set; a built-in
   browser → `"in-app"`; no `PushManager` → `"no-push"`; anything else →
   `"browser"`. Built-in browsers have no `PushManager` either, hence
   `"in-app"` first. `PushManager` exists only in secure contexts, so on
   an http dev server every browser but Chrome and Samsung reads
   `"no-push"`: the wrong wording, but only in development. Edge reads
   `"browser"` until the open check below says it installs.
4b. **`data-pwa-browser`** on iOS: `"safari"`, `"chrome"`, `"firefox"`,
   `"edge"`, `"duckduckgo"` or `"other"`, from the user agent (`CriOS/`,
   `FxiOS/`, `EdgiOS/`, `DuckDuckGo/`). For the sheet's wording only.
5. **Where to go: Chrome on Android, Safari on iOS.** On Android the button opens
   `intent://<host><path><query>#Intent;scheme=https;package=com.android.chrome;end`:
   the page's own URL, so whatever it carries (an invitation's
   `redirect_to`, a `next`) carries over. Not its `#fragment`: the
   intent's own `#Intent;…` takes its place, so a fragment is dropped. If
   Chrome isn't installed, Android offers it on the Play Store; if it's
   disabled (some Samsung users do), the Play Store page offers to enable
   it, an extra step, checked on a phone. Samsung Internet isn't targeted:
   Chrome is on nearly every Android phone, Samsung's included. On iOS
   (a built-in browser, or Brave), `x-safari-https://` plus the "tap •••"
   text, as today; Safari, because only its install is known to bring
   the session along.
6. **The install banner yields.** `showInstall` is false wherever
   `data-pwa-elsewhere` is set, so Brave's `beforeinstallprompt` never
   offers a shortcut posing as an install. This changes today's behavior
   on iOS too: in a built-in browser (and in Brave, if it can be told)
   `monk_install` no longer offers its Add to Home Screen sheet, which
   couldn't work there. A fix, but a visible change for apps that already
   exist: the upgrade guide and the CHANGELOG say so.
7. **A helper, `<%= monk_open_in_browser %>`.** Hidden until
   `register.js` shows it (`data-pwa-elsewhere` set). It holds:
   - a text per reason, each overridable:
     - `in_app:` "To install {name} and get notifications, open it in Chrome."
     - `no_push:` "This browser can't show {name}'s notifications. Open it in Chrome to install it."
     - `browser:` "To install {name} as an app with notifications, open it in Chrome."
     - On iOS, the `in_app` text says Safari.
     - These defaults promise notifications only when `Monk::Push` is
       configured. Without it they don't: "To install {name}, open it in
       Chrome." (and `no_push` isn't a reason worth naming: it reads as
       `browser`).
   - a link styled as a button, "Open in Chrome" (iOS: "Open in Safari"),
     `<a class="monk-open-browser__button" data-monk-open-browser>`, whose
     `href` `register.js` sets once it knows the platform: the intent, or
     `x-safari-https://`. A tap on a real link is the user gesture
     Chromium browsers require before following `intent://`, nothing has
     to catch a click, and a test reads the `href`. The URL comes from a
     pure function in `platform.js`, `openUrl({ platform, location })`;
   - "Copy link" (`navigator.clipboard.writeText(location.href)`, with
     "Copied" for 2 s), for a browser that ignores the intent. Hidden when
     there's no `navigator.clipboard`;
   - on iOS, the "Or tap ••• and choose Open in Safari." line;
   - "Not now", which hides the banner for this browser
     (`localStorage`, `monk-pwa:elsewhere-dismissed`). It isn't a
     "never": the banner returns after 7 days. Built-in browsers often
     clear `localStorage`, so there "Not now" may last only the visit; the
     guide says so.
   - BEM classes (`monk-open-browser`, `__text`, `__button`, `__copy`,
     `__ios`, `__dismiss`) and no styles, like `monk_install`.

   Why a second helper, not a state of `monk_install`: the two never show
   together, but they go in different places (this one before sign-in on
   Android, the install banner after sign-in on iOS) and hold different
   things (a link, Copy link and Not now; a button and a sheet). One
   helper with both would still be placed twice.
7b. **`monk_install`'s iOS sheet, per browser.** Its first step's text
   is chosen by `data-pwa-browser`: `share:` (Safari, "Tap Share"),
   `share_chrome:` ("Tap Share in the address bar"), `share_menu:`
   (Firefox, DuckDuckGo, other: "Open the menu, then Share"). Each
   overridable, as today. On iOS, the sheet also says "Then open it from
   your Home Screen; sign in there with a code if it asks." only outside
   Safari (`signin_elsewhere:`), for a browser whose install may not copy
   the session.
8. **Before sign-in, on Android.** The guide says where to put it: on
   the pages a link lands on, before sign-in (sign-in, an invitation).
   Android's installed app shares Chrome's cookies, so whoever signs in in
   Brave signs in again in Chrome. That's the opposite of iOS, where
   installing comes after sign-in (Safari's session is copied into the app
   at install). The helper renders the same everywhere; the guide shows
   both placements. Signing in by code (0.28) works in any browser, so the
   banner never blocks.

   The magic link signs in wherever it opens: the email's link opens in
   the default browser, so someone whose default is Brave is signed in
   there before seeing any banner, and arrives in Chrome signed out. So
   the guide puts the banner on the sign-in form itself, above the email
   field, to switch before asking for a link; in Chrome they then sign in
   with the code or a new link. And never on a page whose URL is
   single-use (`/auth/callback/<token>`, an invitation token consumed on
   GET): reopened in Chrome, it would fail. A page that consumes a token
   redirects to a plain URL first, and the banner goes there.
9. **Events:** `monk-pwa:elsewhere { reason }` when shown, and
   `monk-pwa:open-browser { target }` on the click, for an app's metrics.
   Nothing is sent anywhere by Monk.

Not decided here (open checks, on real phones, before the release):
whether DuckDuckGo opens the Chrome intent, and what it shows; whether
Brave's push works with its Google setting on (if it does, `"browser"`
for Brave still holds: no real install); Edge on Android (it may install
its own way: if so, it joins the allowlist); what Vivaldi, Kiwi and
DuckDuckGo report in `userAgentData.brands`, and that Brave's include
`"Brave"`; whether Chrome disabled on a Samsung phone ends in a usable
Play Store page. On iOS: whether Firefox and
DuckDuckGo really add a web app; whether Brave sets `navigator.brave`
(if not, Brave can't be told from Safari, and its users see Safari's
sheet, as today); whether an app added from Chrome starts signed in;
whether Brave and DuckDuckGo open `x-safari-https://`.

## Steps

One commit per step, on `main_dev/v_0_31`.

1. **`platform.js`:** `androidInstaller(userAgent, { brands, brave })` →
   `"chrome" | "samsung" | null` (brands first, the user agent only
   without them), `elsewhere({ platform, userAgent, brands, brave,
   pushManager, standalone })` → `"in-app" | "no-push" | "browser" | null`
   in decision 4's order, and `openUrl({ platform, location })` → the
   intent (no fragment) or `x-safari-https://` URL.
   `test/js/pwa_platform.test.js`: real user agents for Chrome, Samsung
   Internet, Brave (Chrome's UA plus `brave`), DuckDuckGo, Firefox, Edge,
   Opera, a WebView, Instagram and Telegram on Android, each with and
   without its brands; a fork with Chrome's UA and no `"Google Chrome"`
   brand (→ `"browser"`); a built-in browser without `PushManager` (→
   `"in-app"`, not `"no-push"`); Safari, Chrome, Firefox, Edge,
   DuckDuckGo, Brave (Safari's UA plus `brave`) and Instagram on iOS;
   desktop Chrome (null); `openUrl` with a query and a fragment. Also
   `iosBrowser(userAgent)` for `data-pwa-browser`.
2. **`register.js`:** sets `data-pwa-elsewhere`, emits
   `monk-pwa:elsewhere`; `showInstall` takes `elsewhere` and is false when
   it's set; sets each `[data-monk-open-browser]`'s `href` from `openUrl`
   and emits `monk-pwa:open-browser` on its click (without stopping it);
   `[data-monk-copy-link]` copies; `[data-monk-open-browser-dismiss]` hides
   it, as decided. Showing the banner reads the attribute and the
   dismissal.
3. **`monk_open_in_browser`** in `Monk::Pwa::Helpers`, with its texts
   (with or without notifications, by whether `Monk::Push` is configured)
   and the manifest's name, and `monk_install`'s per-browser steps (7b);
   `test/pwa_helpers_test.rb` (markup, escaping, overrides, the texts with
   and without Push, nothing when Pwa isn't configured).
4. **Browser tests** (`test/pwa_browser_test.rb`, headless Chrome with an
   overridden user agent and brands, `Emulation.setUserAgentOverride`'s
   `userAgentMetadata`): Brave's user agent is Chrome's, so what's tested
   is its `"Brave"` brand (and, without brands, a `navigator.brave` stub):
   either shows the banner and hides `monk_install`; Chrome's Android UA
   with `"Google Chrome"` shows neither until `beforeinstallprompt`; the
   link's `href` is the right `intent://` URL; Not now keeps it hidden
   after a reload.
5. **Scaffold:** `monk add pwa`'s layout snippet and sign-in page include
   `<%= monk_open_in_browser %>`; the scaffold's CSS gets a few lines for
   it. *As built:* `monk add pwa` writes no layout, sign-in page or CSS
   (a generator only creates files and appends lines; the sign-in page
   is auth's), so, like `monk_install` and `monk_offline`, its SETUP.md
   section says where the helper goes, with the CSS to start from, and
   its AGENTS.md section how it works and the single-use-URL pitfall.
6. **Docs:** `docs/guides/pwa.md`'s "Leaving a chat app's built-in
   browser" becomes "Getting to a browser that installs": the table above,
   the helper, the placement before sign-in on Android (on the sign-in
   form, before a link is asked for; never on a single-use URL), a
   dropped `#fragment`, "Not now" in built-in browsers, the open checks.
   The 0.31 section in `docs/guides/upgrading.md`: add the helper, delete
   the app's own `[data-open-browser]` handler and its CSS, and the
   install banner no longer showing in iOS built-in browsers. CHANGELOG
   (that change included), version 0.31.0, the roadmap.
7. **On real phones, after release** (with monk_talk's 0.4.11 on
   staging): Brave, DuckDuckGo, Firefox, Edge, Vivaldi, a Samsung phone
   with Samsung Internet (and one with Chrome disabled), Instagram's and
   Telegram's browsers. Each one ends in Chrome
   (or stays, for Samsung Internet), on the same URL, and installs. On an
   iPhone: Safari, Chrome, Firefox, DuckDuckGo and Brave, plus Instagram's
   browser. Each one adds the app, or ends in Safari on the same URL; the
   installed app then opens signed in, or signs in by code, and gets a
   push. Results go back into the guide's tables.

## Later

- **Android 17's installer.** Once it's on enough phones and a browser
  exposes it to pages (or a page can reach it), Brave and the others may
  install for real; then the allowlist grows. To recheck in mid-2027.
- **The push switch's own message.** `data-push-state="unsupported"`
  already covers DuckDuckGo; an app could word it "open in Chrome" by
  reading `data-pwa-elsewhere`. Only a guide example, unless apps ask.
