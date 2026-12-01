# Installable app — `Monk::Pwa`

Makes the app installable: on a phone's Home Screen, or as a desktop app
from the browser's address bar, opening in its own window. On iOS it's
also what web push needs: notifications only reach an app added to the
Home Screen ([`push.md`](push.md)).

```
monk add pwa
```

needs no other module, and writes:

- `public/manifest.webmanifest`: the app's name (from its directory),
  colours, start URL, display mode and icons;
- `public/icons/`: placeholder icons, 192 and 512 px, a maskable 512 px
  one, and a 180 px `apple-touch-icon.png` for iOS;
- `public/sw.js`: the service worker;
- `public/offline.html`: the page shown when a page can't load offline;
- `config/pwa.rb`: `Monk::Pwa.configure`;
- `test/pwa_test.rb`.

There's nothing else to wire: the layout's `<%= monk_head %>` links the
manifest, the theme colour and the iOS icon, and loads Monk's
`/_monk/pwa/register.js`, which registers `/sw.js` for the whole site,
and `/_monk/pwa/offline.js`, which says when the page is offline
([`offline.md`](offline.md)). Add `<%= monk_offline %>` to the layout for
its banner.

## Make it yours

- **The name.** `name` (on the install prompt and the splash screen) and
  `short_name` (under the icon) start as the app's directory name. Set the
  ones people should see.
- **The icons.** Replace each placeholder with an image of the same size.
  The maskable one keeps its content inside the middle 80%: Android crops
  it to a circle or a rounded square.
- **The colours.** `theme_color` colours the title bar, and Monk's
  `theme-color` meta reads it from the manifest; `background_color` is the
  splash screen's.

## Checked at boot

`Monk::Pwa.configure` reads the manifest and fails the boot
(`Monk::Pwa::InvalidManifestError`) unless a browser could install the app
from it:

- valid JSON, with `name` and `short_name` (and no `{{app}}` left in them);
- a `start_url`, and `display` one of `standalone`, `fullscreen`,
  `minimal-ui` (`browser` isn't installable);
- a 192×192 and a 512×512 icon whose `purpose` includes `any`;
- every local file it names, `public/sw.js` and
  `public/icons/apple-touch-icon.png` (or `configure(apple_touch_icon:)`).

## The service worker

`public/sw.js` is the app's own file, at the root, because a service
worker only controls pages under its own path. It's linked by its plain
path, never `asset_path`: its URL is its identity, so a `?v=` would make
every deploy a new registration. It's served `must-revalidate`, and
registered with `updateViaCache: "none"`, so an edited `sw.js` is picked
up on the next page load and takes over open pages at once.

It steps in for **page loads only, and only when they fail**: no
network, or the proxy answering for an app that's down (502, 503, 504).
Then it shows `public/offline.html`, stored in a cache named
`monk-offline` when the worker installs and refreshed once per start of
the worker ([`offline.md`](offline.md#level-0-what-monk-does)). Every
other request, and every answer that came, goes through untouched and is
never stored: it never answers Live's resync (a fetch of the page, not a
page load) from a cache, never caches a login redirect, and never touches
`/_monk/` paths. Storing pages to read offline is the app's to add:
keep those requests out of it ([`offline.md`](offline.md#level-1-a-page-stored-for-offline)).

The end of the file shows web push messages as notifications; it does
nothing until push is set up ([`push.md`](push.md)). For their clicks,
each page running as the installed app (`display-mode: standalone`)
tells the worker so, through `register.js`, and the worker keeps the
note in a cache named `monk-pwa-app-windows`. Caching code that deletes
the caches it doesn't know should keep that one and `monk-offline`.

`register.js` reports on `document`: `monk-pwa:registered` (`{ scope }`),
`monk-pwa:unsupported` (`{ reason: "no-service-worker" | "insecure" }`),
`monk-pwa:failed` (`{ message }`), `monk-pwa:installable`,
`monk-pwa:installed`, `monk-pwa:elsewhere` (`{ reason }`) and
`monk-pwa:open-browser` (`{ target: "chrome" | "safari" }`, [below](#getting-to-a-browser-that-installs)),
and, with auth, `monk-pwa:own-session` (`{ status }`,
[`auth.md`](auth.md#the-installed-iphone-apps-own-session)).

## Helping people install

Nothing tells a person they can install the app, and on iOS there's no
prompt at all: Add to Home Screen is in Safari's Share menu. Monk helps
in two ways.

**Where the page runs.** `register.js` sets, on `<html>`:

| Attribute | Value |
|---|---|
| `data-pwa-standalone` | `"true"` in the installed app, `"false"` in a tab |
| `data-pwa-platform` | `"ios"`, `"android"` or `"other"` (an iPad reporting itself as a Mac counts as iOS) |
| `data-pwa-installable` | present once Chrome offered to install (`beforeinstallprompt`) |
| `data-pwa-in-app` | present in a chat or social app's built-in browser, guessed from the user agent (Instagram, Facebook, LinkedIn, Line, TikTok, Telegram; WhatsApp's on iOS can't be told from Safari) |
| `data-pwa-elsewhere` | why to offer another browser, one that installs: `"in-app"`, `"no-push"` or `"browser"` ([below](#getting-to-a-browser-that-installs)) |
| `data-pwa-browser` | on iOS, `"safari"`, `"chrome"`, `"firefox"`, `"edge"`, `"duckduckgo"` or `"other"`: where its Share button is |

so CSS can show the right thing with no JavaScript of the app's own:

```css
.install-hint { display: none; }
[data-pwa-platform="ios"][data-pwa-standalone="false"] .install-hint { display: block; }
```

**A banner.** `<%= monk_install %>`, in the layout or a page, renders a
banner with a button, and an iOS sheet (a `<dialog>`: Tap Share, then Add
to Home Screen, with iOS's two icons). It's hidden until `register.js`
shows it: on iOS, where the button opens the sheet, and on Android once
Chrome offered its prompt, which the button opens. Never in the installed
app, nor on a desktop, nor where `data-pwa-elsewhere` is set: there
`monk_open_in_browser` offers a browser that installs instead.

Most iOS browsers can Add to Home Screen, each with its Share button in
a different place, so the sheet's first step follows `data-pwa-browser`:
`share:` in Safari ("Tap Share"), `share_chrome:` in Chrome ("Tap Share
in the address bar"), `share_menu:` in the others ("Open the menu, then
Share"). Outside Safari it adds `signin_elsewhere:` ("Then open it from
your Home Screen, and sign in there with a code if it asks."): only
Safari's install is known to bring its session into the app;
`signin_elsewhere: nil` leaves the line out.

The markup has BEM classes (`monk-install`, `__text`, `__button`,
`__sheet`, `__steps`, `__step`, `__icon`, `__close`) and no styles: the
app styles it. Every text can be overridden, for another language say:

```erb
<%= monk_install text: "Installa l'app.", button: "Installa", share: "Tocca Condividi",
                 share_chrome: "Tocca Condividi nella barra degli indirizzi",
                 share_menu: "Apri il menu, poi Condividi", add: "poi Aggiungi alla schermata Home",
                 signin_elsewhere: "Poi aprila dalla schermata Home, e accedi lì col codice se lo chiede.",
                 close: "OK" %>
```

## Getting to a browser that installs

A link to the app usually reaches someone in a chat app, and opens in
whatever browser they use. Not every browser can install the app:

| Android browser | Installs a real app | Web push |
|---|---|---|
| Chrome | yes (a WebAPK: in the launcher, its own window) | yes |
| Samsung Internet | yes (its own WebAPK) | yes |
| Brave | no: a shortcut that opens inside Brave | off by default, unreliable |
| DuckDuckGo | no | no: no Push API |
| Firefox | no: a shortcut | yes |
| A chat app's built-in browser | no | no |

On iOS every browser is WebKit, and most can Add to Home Screen (Safari,
Chrome, Edge; Firefox and DuckDuckGo reportedly); the app is the same
whichever added it. Brave can't, nor can a chat app's built-in browser.

**Where the page is.** `register.js` sets `data-pwa-elsewhere` on
`<html>` where the app can't be installed, with why:

| Value | Where |
|---|---|
| `"in-app"` | a chat app's built-in browser (Android and iOS) |
| `"no-push"` | on Android, a browser with no Push API: DuckDuckGo, an app's WebView |
| `"browser"` | on Android, any other browser but Chrome and Samsung Internet (Brave, Firefox, Edge, Opera, ones we don't know); on iOS, Brave |

Never in the installed app, nor on a desktop. On Android it's an
allowlist: Chrome is told by `navigator.userAgentData`'s brands
(`"Google Chrome"`), since Brave and other forks send Chrome's user
agent; without brands (an http page), by the user agent and
`navigator.brave`.

**A banner.** `<%= monk_open_in_browser %>` renders a banner, hidden
until `register.js` shows it where `data-pwa-elsewhere` is set, holding:

- the text for the platform and reason (notifications are mentioned
  only when `Monk::Push` is configured);
- a link to the same page, query included, in **Chrome** on Android
  (`intent://…#Intent;scheme=https;package=com.android.chrome;end`, which
  names Chrome rather than the default browser; if Chrome is missing,
  Android offers it on the Play Store) or in **Safari** on iOS
  (`x-safari-https://`). A `#fragment` isn't carried over;
- "Copy link", for a browser that ignores the link;
- on iOS, "Or tap ••• and choose Open in Safari.", since Apple doesn't
  document `x-safari-https://` and some apps block it;
- "Not now", which hides it for 7 days in this browser. Built-in
  browsers often clear their storage, so there it may come back on the
  next visit.

BEM classes (`monk-open-browser`, `__text`, `__button`, `__copy`,
`__ios`, `__dismiss`) and no styles. Give it a `display` and keep
`[hidden]` working:

```css
.monk-open-browser { display: grid; gap: .5rem; padding: 1rem; border: 1px solid; border-radius: .5rem; }
.monk-open-browser[hidden], .monk-open-browser [hidden] { display: none; }
```

Every text can be overridden:

```erb
<%= monk_open_in_browser in_app: "Per installare l'app, aprila in Chrome.",
      no_push: "Questo browser non mostra notifiche. Apri in Chrome.",
      browser: "Per installarla come app, aprila in Chrome.",
      ios_in_app: "Per installare l'app, aprila in Safari.", ios_browser: "Aprila in Safari.",
      button: "Apri in Chrome", ios_button: "Apri in Safari", copy: "Copia link", copied: "Copiato",
      ios_hint: "Oppure tocca ••• e scegli Apri in Safari.", dismiss: "Non ora" %>
```

**Where to put it: before sign-in, on Android.** Android's installed
app shares Chrome's cookies, so someone who signs in in Brave signs in
again in Chrome. Put the banner on the pages a shared link lands on:
the sign-in form, above the email field, and an invitation. A login
link from the email opens in the default browser and signs in there,
so switching before asking for a link saves a second sign-in; in Chrome,
the code ([`auth.md`](auth.md#signing-in-with-a-code)) or a new link
signs in. On iOS it's the other way round: Safari's session is copied
into the app at install, so the install banner goes after sign-in. The
helper renders the same everywhere, so both placements work.

Never put it on a page whose URL works only once (a login link's
callback, an invitation token consumed on GET): reopened in Chrome, it
fails. Redirect such a page to a plain URL first, and put the banner
there.

**Events.** `monk-pwa:elsewhere` (`{ reason }`) when the attribute is
set and the page has the banner, `monk-pwa:open-browser` (`{ target }`)
on a tap of its link, for an app's own metrics. Monk sends nothing.

**Not checked yet on real phones** (and reported back here once they
are): whether DuckDuckGo opens the Chrome link; Edge on Android, which
may install its own way; what Vivaldi and DuckDuckGo report as brands;
on iOS, whether Brave sets `navigator.brave` (if not it can't be told
from Safari, and gets Safari's sheet), whether Firefox and DuckDuckGo
add a web app, whether an app added from Chrome starts signed in, and
whether Brave and DuckDuckGo open `x-safari-https://`.

## https

Service workers need https, or `localhost`. A phone opening the dev
server at `http://192.168.x.x` gets none, and can't install the app. To
try it on a phone before deploying, expose the dev server through an
https tunnel.

## Checking it

`test/pwa_test.rb` requests the manifest, its icons, `sw.js` and
`offline.html`, and checks a page links them. By hand, in Chrome: DevTools › Application ›
Manifest lists no errors, Service workers shows `/sw.js` activated, and
the address bar offers to install the app. Monk's own suite does the same
in headless Chrome (`test/pwa_browser_test.rb`), from the files exactly
as `monk add pwa` writes them.
