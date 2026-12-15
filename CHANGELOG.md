# Changelog

All notable changes to this project are documented here. Format is loosely
[Keep a Changelog](https://keepachangelog.com/); versions are as released
in `lib/monk/version.rb`.

## 0.35.0 - 2026-12-15

Working with an agent: the guides ship in the gem, errors say the fix,
one command says the app is done, and the server reloads in development.
`resources` is gone. Existing apps: change the `Gemfile`, copy two
`bin/` scripts, add a section to `AGENTS.md`
([`upgrading.md`](docs/guides/upgrading.md#035)).

### Added

- **Monk's docs in the gem.** It ships `docs/guides`, `docs/design`,
  `docs/adr` and `docs/mail-providers.md`, and a new app's `AGENTS.md`
  says where: `$(bundle info monkrb --path)/docs/guides/`. The
  templates name Monk's docs that way instead of "in the monk repo", and
  a test checks each one ships.
- **`bin/check`** in every new app, around `Monk::Bin.check`: the app
  boots, the test database is migrated and the development one's
  pending migrations are listed (with postgres), the tests pass. Each
  step in its own process, a service that's down explained as the `bin/`
  scripts do; exit 0 only if every step passed.
- **Reload in development.** `bin/server` runs kino under
  `Monk::Bin.reload`, which polls `app/`, `config/` and `.env` and
  restarts it on a change, and after a boot error at the next change.
  `--no-reload` turns it off; staging and production run kino as before.
- **A `Fix:` line on Ractor errors** (`Monk::Shareability`): a block
  whose `self` isn't shareable, one that captures a mutable or reassigned
  local, one that changes a local outside it, and, in the 500's log
  line, a constant that isn't shareable. Settings errors say what to do
  too.

### Removed

- **`resources`**, experimental since it came: the one route shape that
  wasn't `verb(path) { block }`. Write its routes with `get`, `post`,
  `patch` and `delete`.

### Changed

- `.ruby-version` is 4.0.10, in Monk's repo and in a new app.

## 0.34.0 - 2026-12-07

A person's agent can call the app's tools: `Monk::Mcp`. And a `Time`
saved to Postgres keeps its fraction of a second. Existing apps: change
the `Gemfile`; to add mcp, two lines in `config/load.rb`
([`upgrading.md`](docs/guides/upgrading.md#034)).

### Added

- **`Monk::Mcp`** (`require "monk/mcp"`, `docs/guides/mcp.md`, ADR
  0024): an MCP endpoint, so an agent such as Claude Code calls the
  app's tools as a signed-in person. `Monk::Mcp.tool(name:,
  description:, input:) { |args, ctx| }` defines a tool (`ctx.subject`
  is who's acting); `Monk::Mcp.server(name:, tools:)` lists them;
  `post("/mcp") { mcp MCP }` answers, 401 without a valid Bearer token
  (a `Monk::Auth` session). One stateless JSON `POST` for both MCP
  2026-07-28 (`server/discover`, checked headers) and 2025-11-25
  (`initialize`, `ping`). Arguments are checked against the input before
  the block runs; `Monk::Mcp::ToolError` is a message for the agent, any
  other exception is logged. Its own handler, because the `mcp` gem
  can't run in a worker Ractor.
- **`monk add mcp`** (needs auth): `config/mcp.rb`, a `who_am_i` tool in
  `app/tools/` (a new role, loaded after jobs), the `mcp-endpoint` and
  `mcp-connect` examples (the route, and a page giving a signed-in
  person a token and the `claude mcp add` line), a test, and the
  SETUP.md and AGENTS.md sections.

### Fixed

- **A `Time` lost its fraction of a second in Postgres.** Every query
  parameter went as `#to_s`, and `Time#to_s` drops sub-seconds:
  `Model.create(at: Time.now)`, `update`, `where` and `exec_params`
  stored or compared a time truncated to the second. A `Time` now goes
  with its microseconds and offset, on every connection
  `Monk::Persistence::Pg` opens.

## 0.33.0 - 2026-12-07

An app can call an LLM with its own key: `Monk::Llm`. Existing apps:
change the `Gemfile`; to add it, one line in `config/load.rb`
([`upgrading.md`](docs/guides/upgrading.md#033)).

### Added

- **`Monk::Llm`** (`require "monk/llm"`, `docs/guides/llm.md`, ADR
  0023): `Monk::Llm.chat(prompt:, system:)` returns the answer's text,
  its token usage, why it stopped and the provider's JSON. Accounts are
  URLs (`LLM_URL`): `anthropic://`, `openai://` for any OpenAI-compatible
  API (Ollama and other local servers with `tls=false`), and `fake://`,
  whose answer is the prompt, in development and test. Plain `Net::HTTP`,
  so it runs in routes and jobs: the LLM gems can't run in a worker
  Ractor. `Monk::Llm::BadRequest` for refusals retrying can't fix,
  `Monk::Llm::Error` for the rest.
- **`monk add llm`**: `config/llm.rb`, the `llm-translate` example route,
  a test on `fake://`, and the SETUP.md, AGENTS.md and production env
  sections.

## 0.32.3 - 2026-12-07

Four constants a worker Ractor reads are now shareable. Existing apps:
`bundle update monkrb`, nothing else.

### Fixed

- **`where(col: { gt: 5 })` raised in a route.** The comparison
  operators were a frozen Hash of unfrozen strings, so a worker Ractor
  reading them raised `Ractor::IsolationError`. The same held for the
  loopback hosts `Monk::Push.subscribe` checks, the urgencies a push
  `DeliveryJob` checks, and the SMTP errors a mail `DeliveryJob` treats
  as permanent, read only when a delivery failed. A test now checks every
  Monk constant is shareable, except a listed few only boot reads.

## 0.32.2 - 2026-12-07

A plain-string response is sent as text, and a used login link goes back
to the login page. Existing apps with auth: change one route by hand
([`upgrading.md`](docs/guides/upgrading.md#0322)).

### Fixed

- **A route returning a plain string sent no content-type.** A String
  body (`get("/hello") { "Hello" }`, `halt(401, "Expired.")`) now goes
  out as `text/plain; charset=utf-8` unless the route set its own;
  `render`, `json` and empty bodies are unchanged.
- **An expired or used login link showed a bare text page.** The
  `/auth/callback/:token` route `monk add auth` writes now redirects to
  `/login` with that message as a flash, where a new link or code can be
  asked for. Existing apps: change the route by hand.

## 0.32.1 - 2026-12-07

A patch is no longer undone by the resync it races. Existing apps:
nothing to change; appended items should have an `id`
([`upgrading.md`](docs/guides/upgrading.md#0321)).

### Fixed

- **A patch that arrived during a resync's fetch could be undone by it.**
  The response, rendered before the patch's change, was morphed over it,
  and nothing resynced again: since 0.29 this could happen on any page
  load. The ops received during the fetch are now applied again after the
  morph. `append` and `prepend` morph an element whose `id` is already a
  child of the target in place instead of adding it twice, so give
  appended items an `id`.
- **The upgrading guide missed a step for apps with pwa.** The 0.29 and
  0.31 sections now say to replace the pwa sections of `AGENTS.md` and
  `SETUP.md` with this Monk's: since 0.31 they say where
  `monk_open_in_browser` goes, and `monk add` never rewrites them.

## 0.32.0 - 2026-12-01

An app can ask Live to refetch its page: search as you type. Existing
apps: nothing to change ([`upgrading.md`](docs/guides/upgrading.md#032)).

### Added

- **`monk-live:refetch`**, an event the app dispatches on `document` after
  changing the URL (`history.replaceState`): the Live client refetches
  the page the URL names and morphs it in, as a resync, keeping the
  focused field's value. Refetches asked during a fetch become one more
  fetch, of the latest URL. On any page that loads the client, with live
  topics or without. `resynced` reports it with `{ reason: "app" }`.
  The Live guide has a "Search as you type" recipe over a plain GET form.

### Fixed

- **A patch could be lost around a resync that ran before the server
  acknowledged a subscribe.** A resync that finished before the first
  acknowledgement (one asked when the page came back, or a refetch)
  cancelled the resync that follows it, so a change published before the
  subscribe stayed out of the page. Such a resync no longer counts as
  catching up (ADR 0021, amended).
- **A patch to a topic a resync brought could be lost.** A resync that
  subscribes to topics its new page shows now resyncs once more after
  they're acknowledged, as on the first connect.

## 0.31.0 - 2026-11-30

Installing from any browser. Existing apps with pwa: add one helper, and
delete the guide's "Open in browser" recipe if they copied it
([`upgrading.md`](docs/guides/upgrading.md#031)).

### Added

- **`<%= monk_open_in_browser %>`.** On Android only Chrome and Samsung
  Internet install a real app with web push. In any other browser
  (Brave, DuckDuckGo, Firefox, a chat app's built-in one, ones Monk
  doesn't know) the banner offers to open the same page in Chrome: an
  `intent://` naming Chrome, where the guide's recipe opened the default
  browser. On iOS, from a chat app's browser or Brave, Safari. With Copy
  link, and Not now for 7 days. Its texts mention notifications only
  when `Monk::Push` is configured.
- **`data-pwa-elsewhere`** on `<html>` (`in-app`, `no-push`, `browser`)
  and **`data-pwa-browser`** on iOS. Chrome is told from Brave and other
  forks sending its user agent by `navigator.userAgentData`'s brands.
- **Events `monk-pwa:elsewhere` and `monk-pwa:open-browser`.**

### Changed

- **`monk_install` doesn't show where another browser is offered**: in a
  chat app's browser on iOS, whose Add to Home Screen sheet couldn't
  work there, and in Brave on Android, whose install prompt only makes a
  shortcut.
- **`monk_install`'s iOS sheet follows the browser**: where Share is in
  Safari, in Chrome's address bar, or in the menu, and outside Safari a
  line saying to sign in inside the app if it asks (`share_chrome:`,
  `share_menu:`, `signin_elsewhere:`).

## 0.30.0 - 2026-11-27

Batched topic authorization in Live. Existing apps: nothing to change,
unless a rule's block returns a collection
([`upgrading.md`](docs/guides/upgrading.md#030)).

### Added

- **`Monk::Live.authorize(..., batch: true) { |subject, topics| ... }`.**
  The block decides all of a subscribe message's topics that the rule
  matches first, in one call, and returns the allowed ones (an Array or
  a Set). With `db_pool:`, one pool call and one query per message
  instead of one per topic: a page subscribing to a topic per row no
  longer runs a query per row on every load and reconnect. Fails closed
  for the whole group; `true` never means "all" (ADR 0009, amended).

### Changed

- **A single-topic rule whose block returns an Array, a Set or a Hash
  denies.** Such a result is truthy even when empty, so a batch block
  declared without `batch: true` would have let every topic in. The
  denial is logged.
- **A rule block that raises is logged**, not only denied, with the rule
  and the exception.

## 0.29.0 - 2026-11-27

Live's first-connect resync, and a baseline for offline. Existing apps:
nothing to change for Live, a few files for pwa
([`upgrading.md`](docs/guides/upgrading.md#029)).

### Fixed

- **A change published while a page loads is no longer lost.** Between
  the server's render of a page and its socket's subscribe (hundreds of
  milliseconds on a phone), a published patch reached nobody, and nothing
  noticed: Live resynced only after a reconnect, and `seq` is per
  connection. Every connect now resyncs once the server acknowledges the
  subscriptions, the first included (ADR 0021, amending 0011). The cost:
  one more request per load of a page with `data-live-topic`.

### Changed

- **`monk-live:resynced` carries a `reason`**: `"first"` (every page
  load), `"reconnect"` or `"gap"`. Code that runs on it now runs right
  after each load too.
- **Live doesn't ask again for a topic the server denied** on the same
  connection, now that every load reconciles topics.
- **The scaffolded `sw.js` has a `fetch` handler**, for page loads only:
  when one fails (no network, or 502/503/504), it answers with the app's
  `public/offline.html`. Every other request passes through, and nothing
  is stored (ADR 0022).

### Added

- **Offline, level 0, with `Monk::Pwa`.** After 2 s without a
  connection, `/_monk/pwa/offline.js` sets `<html data-monk-offline>` to
  `network`, `server` or `unreachable`, shows `<%= monk_offline %>`'s
  banner and cancels links to the app's other pages, until the app
  answers again; events `monk-offline:offline` and `monk-offline:online`,
  and `monk-offline:check` for an app whose own `fetch` failed.
  `public/offline.html` is scaffolded and checked at boot. Reading pages
  and sending writes offline are the app's, with the new
  [`offline.md`](docs/guides/offline.md).
- **`GET /_monk/up`** in every app: `204` before routing, with no
  session, database or log line. The offline client's "is it back?", and
  the deploy's health check: the `Caddyfile` and `compose.yaml` that
  `monk add deploy` writes now use it.

## 0.28.2 - 2026-11-26

The download route is never cached. Existing apps with storage: one line
in each download route ([`upgrading.md`](docs/guides/upgrading.md#0282)).

### Changed

- **0.28.1's advice to cache the download redirect is reversed.** In an
  iPhone app installed on the Home Screen, an image behind a cached
  cross-origin 302 stopped loading after the app was in the background,
  while the link it pointed to still worked. The storage guide's route,
  the scaffold's `storage-download` example and the storage `AGENTS.md`
  section now set `cache-control: no-store` first, which also keeps a
  404 from being cached and hiding a file uploaded after it. Only the
  signed link's bytes are cached, as 0.28.1 made them on S3, so a page
  load costs one small request to the app per file, not a download
  ([`storage.md`](docs/guides/storage.md#caching)).

## 0.28.1 - 2026-11-25

Downloads the browser caches. Existing apps with storage: one line in
each download route ([`upgrading.md`](docs/guides/upgrading.md#0281)).

### Fixed

- **A signed S3 link is cached by the browser.** A bucket sends no
  `Cache-Control`, so an `<img>` behind a download route asked the bucket
  again on every page load, and showed its placeholder first. `url` now
  signs `response-cache-control=private, max-age=<expires_in>` into the
  link, and the bucket answers with that header, as the file backend
  already did. Checked on Hetzner (Ceph RGW) and floci; a provider that
  ignores it sends no header, as before.
- **The download route caches its redirect.** The storage guide's route
  and the scaffold's `storage-download` example set
  `cache-control: private, max-age=<expires_in>` before `redirect`, so
  the browser skips the app's 302 too
  ([`storage.md`](docs/guides/storage.md#caching)).

A file replaced under the same key now stays cached up to `expires_in`
(an hour by default), plus as long again for a cached redirect: write a
new key when the content changes.

## 0.28.0 - 2026-11-24

A smoother first sign-in, from walking a real app's invitation and
sign-up flows on phones. Upgrading an app with auth takes a few steps:
[`upgrading.md`](docs/guides/upgrading.md#028).

### Added

- **A 6-digit sign-in code beside the magic link**, for where a link
  can't work: the installed app on an iPhone (Mail opens links in
  Safari), or a page opened in a chat app's built-in browser.
  `Monk::Auth.redeem_code(email, code)` redeems the same login token as
  the link; five wrong codes use it up, and ten for one address in an
  hour lock that address's codes until the hour is up. The scaffold's
  login page becomes the code form, with `POST /auth/code`, and the
  mail's subject starts with the code
  ([`auth.md`](docs/guides/auth.md#signing-in-with-a-code)).
- **Sessions renewed by use**: once less than half of `session_ttl` is
  left, a request moves it to now + `session_ttl` and reissues the
  cookies, one write per session per half TTL. `session_max_age:` caps a
  session's whole life
  ([`auth.md`](docs/guides/auth.md#sessions-renewed-by-use)).
- **The installed iPhone app's own session.** Add to Home Screen copies
  Safari's session into the app, so logging out in one ended both.
  `register.js` now asks `POST /auth/own` once, on the app's first
  launch, and `own_session!` (`Monk::Auth.split`) gives it a session of
  its own ([`auth.md`](docs/guides/auth.md#the-installed-iphone-apps-own-session)).
- **`redirect_allowlist` takes Regexps**, matched against the whole
  path, and an allowed path may carry a query string.
  `Monk::Auth.allowed_redirect?(path)` makes the same check for a route,
  and `Monk::Auth.redirect_for(token)` says where an expired or used
  link was going ([`auth.md`](docs/guides/auth.md#where-a-login-returns)).
- **Helping people install the app.** `register.js` sets
  `data-pwa-standalone`, `data-pwa-platform`, `data-pwa-installable` and
  `data-pwa-in-app` on `<html>`, and emits `monk-pwa:installable` and
  `monk-pwa:installed`. `<%= monk_install %>` renders an install banner
  with an iOS sheet (Share, then Add to Home Screen), unstyled, every
  text overridable. `pwa.md` shows how an app can add an "Open in your
  browser" button for chat apps' built-in browsers
  ([`pwa.md`](docs/guides/pwa.md#helping-people-install)).

### Changed

- **`Monk::Auth.request_login` returns `{ token:, code: }`**, not the
  token alone, and strips and downcases the address.
- **`deliver:` is always called with `redirect_to:` and `code:`** too,
  beside `email:, link:, token:`.
- **Web push outlives an idle session.** A subscription counts until its
  session is revoked, or expired for longer than
  `Monk::Auth.configure(expired_retention:)` (90 days by default), and
  `Monk::Auth.sweep!` keeps expired sessions that long. Logging out still
  stops notifications at once
  ([`push.md`](docs/guides/push.md#subscriptions-belong-to-sessions)).
- New migration `add_login_codes` for auth.

## 0.27.0 - 2026-11-23

### Added

- **`Monk::Mail.check`**: connects, starts TLS and logs in with
  `MAIL_URL`, then quits without sending, so a wrong password or a
  blocked port shows up on deploy, not when nobody gets their login link
  ([`mail.md`](docs/guides/mail.md#checking-mail_url)).
- **`Monk::Storage.check`**: whether a bucket is ready for browsers'
  uploads, writing nothing. It reads the lifecycle rule with the app's
  keys (which proves the keys and the bucket), sends the CORS preflight a
  browser sends from `PUBLIC_URL`, and names each missing rule
  ([`storage.md`](docs/guides/storage.md#checking-a-bucket)).

### Changed

- **Settings that are present but wrong are refused at boot**, in every
  process, instead of failing the first time someone uses the app
  ([`settings.md`](docs/guides/settings.md#values-refused-at-boot)):
  - `PUBLIC_URL` must be an origin only (no path or trailing slash), in
    every environment. Outside development and test it must be
    `https://` and not on a placeholder host (`example.com`, `*.test`,
    ...); `localhost` and IP addresses pass.
  - `LIVE_WS_URL` must be `wss://` outside development and test.
  - `AUTH_SECRET` is refused outside development and test if it contains
    `change-me` or is shorter than 32 characters.
  - `Monk::WebSocket::Server.new(allowed_origins:)` refuses an entry that
    isn't an origin.
  - New `Monk::InvalidSettingError`.
- **`WS_ALLOWED_ORIGINS` lists the origins allowed besides `PUBLIC_URL`**,
  which the scaffolded `bin/websocket_server` now always allows.
- `docs/guides/settings.md` has a table of what each `MONK_ENV` changes.
- **The docs, reviewed for clarity** against the code as it is: every
  guide, a shorter README with a status section, the scaffold's
  `SETUP.md` and `AGENTS.md`, `CONTEXT.md` and the design docs' status
  lines. Finished plans and superseded notes are in `docs/history/`, and
  the steps left from earlier releases are under the roadmap's "Open
  checks".

### Fixed

- **Stopping a database pool no longer hangs** when a worker is still
  connecting, a replacement for one that died, say: `reset!` and the
  process's shutdown waited forever.
- Ruby 4.1 (checked on 4.1.0-preview1): `Monk::Base.freeze!` still names
  the route whose block can't be shared, and the pool logs a worker's
  death the same way as on 4.0.

## 0.26.0 - 2026-11-20

### Added

- **Plain HTML forms.** A `<form method="post">` works with no
  JavaScript:
  - `application/x-www-form-urlencoded` bodies are parsed into `params`,
    with a small nested syntax for the query string and the body alike:
    `a[b]=1` gives `{a: {b: "1"}}`, `a[]=1&a[]=2` gives `{a: ["1", "2"]}`.
  - There are no arrays of hashes, at most 1000 pairs and 8 levels
    deep; past that, or with a key used as both a value and a hash,
    the answer is a 400.
  - `_method=patch|put|delete` in a POST form body routes as that verb
    (never from the query string).
  - The scaffolded login page is a plain form, and the forms guide shows
    a login and a many-field new/edit form in plain ERB, with errors from
    a plain model method. There are no form helpers on purpose: the guide
    and the scaffolded `AGENTS.md` (`## Forms`) carry the patterns.
  - [`forms.md`](docs/guides/forms.md).
- **Cross-site requests refused, on every route, by default.**
  - A browser's POST, PUT, PATCH or DELETE from another site gets a 403,
    with or without auth. The check is modeled on Go 1.25's
    `CrossOriginProtection`: `Sec-Fetch-Site`, else `Origin` against
    `Host`.
  - A request with neither header (curl, a server's webhook) passes.
  - A route that must take other sites' browser requests says
    `allow_cross_origin: true`.
- **`csrf_field`** (with auth) writes the hidden `csrf_token` input, and
  `require_csrf!` accepts that field as well as the `x-csrf-token` header.
- **Flash messages.** `redirect(path, flash: "Saved.")`, and `flash` on
  the next page: one message, in a short-lived cookie cleared by the page
  that reads it. The scaffolded layout shows it.
- **Security headers on every response**: `x-content-type-options:
  nosniff`, `content-security-policy: frame-ancestors 'none'` and
  `referrer-policy: strict-origin-when-cross-origin`. A route replaces
  one by setting it.
- **`monk add deploy`.** It writes the stack for one Linux host with
  Docker, from the modules installed:
  - `compose.yaml`: the app's image as `web`, `ws` and `jobs`, beside
    Postgres, Redis and Caddy;
  - a `Caddyfile` with the `/ws` route;
  - `.env.production.example`;
  - `bin/deploy_env`, which writes `.env.production` on the host with
    fresh secrets and the push key pair.

  A module added later appends its own services and settings. Generators
  declare them with `compose_section` and `production_env_section`.
  [`deploying.md`](docs/guides/deploying.md) section 4.
- **[`deploy-hetzner.md`](docs/guides/deploy-hetzner.md)**: one app on a
  Hetzner Cloud server with Brevo for mail, every step as tested, from
  the accounts to backups and restores.
- **`Monk::Auth.verified_session(raw)`** returns a session's subject and
  expiry; `verify` is built on it.

### Changed

- **`redirect` goes only to this app**, a path or a URL on the request's
  `Host`, unless `allow_other_host: true`. Anything else raises
  `Monk::UnsafeRedirectError`. The storage download example passes
  `allow_other_host: true`.
- **JSON bodies are capped at 1 MB**, like form bodies: past that the
  answer is a 413. Malformed JSON, or JSON that isn't an object, is a
  400; it used to become empty `params`, or crash for an array.
- **`multipart/form-data` gets a 415**, instead of silently empty
  `params`: files go through `Monk::Storage`'s direct upload.
- **Presence: a closed page reads away during the grace, not online.**
  - An installed iPhone app swiped away from the app switcher closes its
    socket without saying hidden first. The person read online for 20 s,
    so a message then sent no push.
  - A process stopping on a deploy still keeps everyone's status.
- **The Live client says hidden on `pagehide` and `freeze` too**, not
  only on `visibilitychange`, so a page closed or frozen without being
  hidden first reads away at once where the browser lets it run.
- **A `csrf_token` cookie that no longer matches its session is
  reissued**, after an `AUTH_SECRET` change or a restore under another
  secret, say. Before, every `require_csrf!` route answered 403, logout
  included, until the browser's cookies were cleared.
- **The scaffolded Dockerfile and `deploying.md`**: a lockfile made
  before Ruby 4's Bundler may list only the developer's platform;
  `bundle lock --add-platform x86_64-linux aarch64-linux` fixes it.

### Fixed

- **A route's `self.status = 422` is sent.** A route block's response
  always went out as 200, and only `halt(422, ...)` set the status. Error
  and 404 handlers send theirs too.

## 0.25.0 - 2026-11-18

### Added

- **Installable app (`monk add pwa`).** A web app manifest with the
  app's name, placeholder icons and a service worker at `/sw.js`, all the
  app's own files in `public/`. `Monk::Pwa.configure` checks them at boot
  the way Chrome does (`InvalidManifestError`), and `<%= monk_head %>`
  links them and registers the worker. The worker has no `fetch` handler,
  so it never gets between Live's resync and the network.
  [`pwa.md`](docs/guides/pwa.md).
- **Web push (`monk add push`).** `Monk::Push.notify(subject, payload)`
  sends a notification to every device where a signed-in person turned
  them on, one job per device. Messages are encrypted (RFC 8291) and
  signed (VAPID, RFC 8292) by Monk itself over OpenSSL, with no gem.
  Subscriptions are tied to the auth session they were made in, so
  logging out stops a device's notifications; a subscription the push
  service reports gone (404/410) is deleted. `push.js` handles the
  page's on/off switch; pwa's `sw.js` shows the notification and brings
  the app to its page on a click, in the installed app rather than a
  browser tab where it's installed. The VAPID contact defaults to
  `PUBLIC_URL`; one Apple refuses (`localhost`, `.example`) fails the
  boot outside development and test. `Monk::Push.subscribed(subjects)` says who can be
  reached, in one query. ADR 0020; [`push.md`](docs/guides/push.md).
- **`monk push keys`** prints a new VAPID key pair.
- **`copy ..., app_name: true`** in a generator fills in `{{app}}` in a
  copied file (pwa's manifest); `monk help MODULE --file` shows it filled
  in inside an app.

### Changed

- **`Monk::Auth.token_hash(raw)`** is public: what `sessions.token_hash`
  holds for a session token, for modules that keep rows per session.
- **`.webmanifest`** files are served as `application/manifest+json`.
- **`JOBS_QUEUES`** is `mailers,push,default` in a new app's `.env` and
  in `bin/jobs`' default: push notifications are sent from the `push`
  queue.

## 0.24.0 - 2026-11-13

### Added

- **Presence: who is online (`monk add presence`).** Whether a signed-in
  person has a page open and visible (`:online`), only hidden ones
  (`:away`), or none (`:offline`, with `last_seen_at`), across tabs,
  devices and WebSocket processes: `Monk::Presence.status(subjects)` and
  `online?(subject)`, one query from any process. Each
  `bin/websocket_server` process counts its signed-in sockets in memory
  and writes what changed once a second to Postgres; a person stays as
  they were for a 20 s grace after their last page closes, so a deploy
  or a phone changing networks changes nobody's status. Every transition
  is settled once across processes, and `Monk::Presence.on_change` runs
  in `bin/server` with each batch of changes, in one process at a time,
  elected through a Postgres lock, with another taking over when it
  stops. The generator writes `config/presence.rb`, the migration, a dot
  partial and an example pushing changes to pages through Live. ADR 0019;
  [`presence.md`](docs/guides/presence.md).

### Changed

- **`ping_interval:` closes silent connections.** A WebSocket connection
  that sends nothing, not even a pong, for two ping intervals is closed:
  a peer that vanished without closing (a phone that changed network)
  used to hold its socket and its subscriptions until the kernel gave
  up, about 15 minutes on Linux. The heartbeat sleeps until its next
  ping or that deadline, whichever is first, and a ping that can't go
  out at once is skipped, so a write blocked on a dead peer's full
  buffer can't keep the close from happening. `ping_interval:` must now
  be at least 5 s (`Server::MIN_PING_INTERVAL`). The scaffolded
  `bin/websocket_server` sets `ping_interval: 25`. A ping that fails
  with a network error (`EHOSTDOWN`, seen on a phone turning Wi-Fi off)
  no longer ends the heartbeat, and with it that close.
- **The Live client on real networks.** While its page is visible it
  sends a ping in Live's protocol (`{"op":"ping"}`, answered with
  `{"op":"pong"}`) every 25 s, and gives up on a socket that answers
  nothing within 10 s instead of waiting for the browser to close it;
  new `monk-live:stale` event, and `disconnected` now carries a
  `reason` (`closed` with its `code`, `timeout`, `restored`). It
  reconnects at once, not after the backoff, when the page is shown
  again, comes back online, resumes or is restored from the
  back/forward cache; it doesn't try while offline, and a hidden page
  tries once, then waits to be shown. Events from a socket it gave up
  on are ignored, so a late close can't start a second connection.
  When its page is hidden it stops pinging and sends `{"op":"hidden"}`
  once (no reply), which presence reads as away at once; on open, a
  visible page pings at once.
- **`config.ru`, `config/load.rb` and `bin/websocket_server`** start
  presence when `config/presence.rb` exists, and do nothing otherwise.
  Existing apps that want presence update them first
  ([`upgrading.md`](docs/guides/upgrading.md), 0.24).

## 0.23.1 - 2026-11-10

### Changed

- **Fewer allocations per request in models and views.** On Ruby 4.0
  every GC stops every worker Ractor, so allocations are what limit a
  process's scaling. A board page (50 messages through a partial) goes
  from 2,157 objects to 1,063, and a JSON read of the same messages
  from 998 to 748, with byte-identical responses; GC time per request
  falls about 30%.
  - `Pg::Model` asks pg for Symbol-keyed rows (`field_name_type`)
    instead of transforming String keys: one Hash per row, not two.
  - An Array condition in `where` (and `find_all`) is one array
    parameter, `col = ANY($1)`, instead of `col IN ($1, ..., $n)`;
    a list of Integers is encoded without a String per id. Same rows,
    nil items included.
  - `<%= %>` escapes with `ERB::Escape.html_escape`, which returns
    text with nothing to escape as is, and appends the result without
    wrapping it in `Raw`; a template's buffer is a `Raw` from the start
    rather than copied into one. `h` uses `ERB::Escape` too.
  - `Context#render` no longer allocates its header key per template.
- **Route blocks run as methods.** `freeze!` defines each route and
  `error` block as a private method of `Monk::Context`, once, and a
  request calls it instead of `instance_exec`-ing the block. Same `self`,
  ivars and return value; a block taking the context (`|c|`) still gets
  it, and one needing two or more arguments keeps `instance_exec`. On
  Ruby 4.1.0-preview1, `instance_exec` in a worker Ractor stops that
  Ractor's own GCs: the heap grew to 1–3.8 GB between global,
  stop-the-world GCs, and 4 workers served 64K req/s. As methods: 148K
  req/s at 225 MB, against 120K at 86 MB on 4.0.7 (`GET /health`, 4
  cores, locally). No change on 4.0.

## 0.23.0 - 2026-10-26

### Added

- **File storage, `Monk::Storage`** (`require "monk/storage"`, ADR 0018,
  `docs/guides/storage.md`). Files are stored by key in any S3-compatible
  bucket (Hetzner, Cloudflare R2, Backblaze B2, AWS, MinIO), chosen by
  one `STORAGE_URL`, and on the local disk in development and test.
  `put`, `get` (with `range:`), `head`, `delete`, `copy`, signed download
  links (`url`, the same URL within an hour so browsers cache it) and
  browser uploads (`presigned_put`, with the type and length inside the
  signature), all from any worker Ractor. SigV4 is Monk's own, with no
  gem. Uploads go from the browser straight to the bucket and downloads
  redirect to it, so no worker Ractor waits on the bytes. The file
  backend behaves like a bucket, signed links and refusals included, at
  `/_monk/storage`. `Monk::Storage::Sniff` tells PNG, JPEG, GIF, WebP,
  Ogg/Opus and PDF from a file's first 64 bytes, and refuses SVG.
  Checked on Hetzner Object Storage: the signed upload limits, CORS for
  browser uploads, the lifecycle rule that expires `tmp/`, and `copy`
  with both addressing styles (`bin/storage_check`).
- **`monk add storage`**: `config/storage.rb`, the upload, confirm and
  download flow as commented examples in `app/routes/storage.rb` (driven
  with `curl`), and a test. No migration and no JavaScript: the guide
  has an uploads table and the browser code to copy. An existing app
  gets it the same way (`docs/guides/upgrading.md`, 0.23).
- **`bin/storage_check`**, in the monk repository: checks a real bucket's
  CORS rule for browser uploads and its `tmp/` lifecycle rule, then
  removes both.

### Changed

- **A new app runs as production in its Docker image.** The scaffolded
  `Dockerfile` sets `MONK_ENV=production`, which a platform's env can
  override (`staging`). Unset, `MONK_ENV` means development, and a deploy
  that forgot it ran that way without an error: mail printed instead of
  sent, magic links logged, auth cookies without `Secure`, demo routes on,
  storage links signed with a public value. `bin/server` now warns when it
  listens beyond the machine (`--bind 0.0.0.0`) with `MONK_ENV` unset,
  `monk new` lists `MONK_ENV` among the values to set before production,
  and `docs/guides/deploying.md` sets it in every platform's example
  (Render's start command is now `bin/server`, so the warning applies
  there too). The deploy guide also gains storage's row.
- **A new app's `Gemfile` asks for `monkrb ~> 0.23`.**
- `docs/framework-comparison.md` is recomputed for 0.23.0, and
  `docs/roadmap.md` moves storage up to 0.23 (it was planned as 0.26).

## 0.22.2 - 2026-10-22

### Fixed

- **A WebSocket handshake no longer dies with "Digest::Base cannot be
  directly inherited in Ruby".** `require "digest"` loads
  `Digest::SHA1` on first use, and a connection Ractor handshaking in
  parallel with the first one could catch the class defined but not yet
  set up. Two handshakes at once right after boot (a connect burst)
  were enough. `Monk::WebSocket` now loads `digest/sha1` when it is
  required, and `Monk::Auth` (login tokens) and `Monk::Assets`
  (development ETags) load `digest/sha2` for the same race on
  `Digest::SHA256` (`docs/history/plan-digest-preload.md`).

## 0.22.1 - 2026-10-20

### Added

- **Several WebSocket processes on one port.** `Server.new(reuse_port:
  true)` binds with `SO_REUSEPORT`, and the scaffold's
  `bin/websocket_server` runs `WS_PROCESSES` processes (1 by default),
  starting that many copies of itself through the new
  `Monk::Bin.spawn_processes!` and passing `TERM`/`INT` on. Each has its
  own heap and its own GC pauses over its share of the sockets, so on
  Ruby 4.0 K processes take about K² times the connects a second
  (`docs/guides/websocket.md`, "Several processes"; plan item 8). An
  existing app copies the new script (`docs/guides/upgrading.md`,
  0.22.1).

### Fixed

- **A WebSocket connect burst queues instead of collapsing.** The server
  caps the handshakes in flight (`Server.new(max_handshakes:)`, 128 by
  default); past the cap, connects wait in the kernel's listen backlog.
  Before, every accepted socket started its handshake at once, and a
  burst past what the process could verify (a restart's reconnect wave)
  filled the `db_pool:` queue and timed most of them out
  (`docs/history/plan-ws-connect-ceiling.md`, item 1).
- **A WebSocket handshake has a deadline and a size limit.** A handshake
  not over within `handshake_timeout:` (10 s by default) is dropped, and a request head past 16 KiB gets a
  `431`. Before, a socket that connected and sent nothing held its
  connection Ractor forever, and a request with no blank line grew
  without limit (item 2).
- **A WebSocket handshake whose session check fails is refused with
  `503`**, and one line on stderr. Before, a `verify` that raised (the
  `db_pool:` full or timed out, the database down) killed the
  connection's Ractor with a backtrace and sent no response. Under
  `authenticate: :optional` it is a `503` too, not an anonymous
  connection. Clients without an `Origin` also get `Retry-After`
  (item 3).

### Changed

- **A WebSocket handshake allocates less.** The request is read with one
  `gets` instead of a String a byte, parsed once instead of twice, and
  its credential worked out once instead of up to three times. Fewer
  objects a connect means fewer GCs, which is what limits connects a
  second once thousands of sockets are open (item 4).
- **A Live subscribe is one registry ask, not one a topic.**
  `Registry#register_many(keys, port)` and `#unregister_many` (on
  `RedisFanout` and `PgFanout` too) take every key at once;
  `Monk::Live`'s subscribe, unsubscribe and cleanup use them. Each fiber
  also reuses one reply port for its asks instead of making one an ask,
  and the registry survives answering an ask whose caller gave up
  (item 5).
- **`bin/websocket_server` runs with GC settings for many open sockets.**
  It starts itself again, once at boot, with
  `RUBY_GC_HEAP_FREE_SLOTS_MIN_RATIO=0.6`, `_GOAL_RATIO=0.8` and
  `_MAX_RATIO=0.9` (`Monk::Bin::WEBSOCKET_GC_ENV`, through the new
  `Monk::Bin.boot_with_env!`), unless the environment sets them. On Ruby
  4.0, with 15K sockets held, 6–30× fewer GCs and p99 to ready at
  300 connects/s from 6.3 s to 1.2 s, for ~30% more memory. An existing
  app adds one line (`docs/guides/upgrading.md`, 0.22.1) (item 7).
  Restarting with the settings carries the warning level (`-W0`) over;
  other flags given to `ruby` itself aren't (`RUBYOPT` is).

## 0.22.0 - 2026-10-13

### Added

- **Recurring jobs.** `Monk::Jobs.recurring "purge_sessions",
  PurgeSessions, cron: "0 3 * * *"`, declared in `config/recurring.rb`,
  is enqueued by `bin/jobs` at each occurrence, once however many job
  processes run. Five-field cron in UTC, plus `@hourly` to `@yearly`. A
  new task first runs at its next occurrence, missed occurrences run
  once, and `skip_if_pending: true` skips a run while the previous one
  hasn't finished. `Monk::Jobs.run_scheduler!(at:)` runs the schedule in
  tests. One checkpoint row per task in the new `monk_recurring_tasks`
  table (ADR 0016, `docs/guides/jobs.md`, "Recurring jobs").
  `monk add jobs` writes `config/recurring.rb` with a commented example
  and the table's migration, and the base `config/load.rb` loads
  `config/recurring.rb` after `app/`. An app that already has jobs:
  `docs/guides/upgrading.md`, 0.22; until then its tests that call
  `Monk::Jobs.clear!` fail on the missing table.
- **A login-email rate limit in `Monk::Auth`.**
  `Monk::Auth.allow_login_request?(email)` allows one login email per
  address per `login_request_interval:` (60 seconds), counted in a new
  `login_requests` table, so across every process. The scaffolded login
  routes use it instead of the per-process `RateLimiter`.
  `Monk::Auth.clear_login_requests!` resets it in tests.
- **Auth cleans up after itself.** `Monk::Auth.sweep!` deletes in batches
  and covers `login_requests`; the new `Monk::Auth::Sweep` job runs it,
  and `monk add jobs`'s `config/recurring.rb` schedules it nightly
  (`monk_auth_sweep`) when auth is installed.
- **An index on `sessions (subject)`**, in the same new auth migration,
  `create_login_requests`. An app that already has auth:
  `docs/guides/upgrading.md`, 0.22, "Auth housekeeping".

## 0.21.1 - 2026-10-09

### Fixed

- **`monk add websocket --transport=postgres` publishes through the
  `:notify` pool.** `config/websocket.rb` declares
  `Monk::Persistence::Pg.pool(:notify, size: 1)` and builds
  `PgFanout.new(..., db_pool: :notify)`, so a process holds one publishing
  connection however many Ractors publish. Before, every `bin/server`
  worker opened its own. `AppWebSocket.start!` starts the pool (with
  Redis it does nothing): `config/load.rb` calls it at the end, which
  covers `bin/server`, `bin/jobs`, `bin/console` and the tests, and
  `bin/websocket_server` calls it too. An existing app: replace
  `config/websocket.rb` with
  `monk help websocket --file config/websocket.rb --transport=postgres`
  and add the last lines of `monk help base --file config/load.rb`.
- **The scaffolded `Dockerfile` builds with `monk add postgres`.** Its
  builder stage installs `build-essential`: `irb`'s dependencies (`erb`,
  `io-console`, `prism`) compile native extensions. The image that runs
  still has no compiler. An existing app: add the `apt-get` line from
  `monk help base --file Dockerfile`.

## 0.21.0 - 2026-10-09

### Changed (breaking)

- **`monk new` no longer takes module flags.** `--postgres`, `--auth`,
  `--mail`, `--jobs`, `--redis` and `--live` are a usage error that shows
  the same command's new form, and nothing is written. Modules are added
  with `monk add MODULE`, on any app, new or existing, or with
  `monk new NAME --with a,b` (ADR 0017, `docs/guides/scaffolding.md`).

### Added

- **`monk add`**: one generator per module (`postgres`, `redis`, `mail`,
  `auth`, `jobs`, `websocket`, `live`). Each adds its dependencies first,
  creates files and appends lines (never edits or replaces one), and
  brings its wiring, commented examples of how to use it (tagged
  `# monk:example`), a test in `test/`, and its sections of `SETUP.md` and
  `AGENTS.md`. Adding a module twice does nothing. A file the module needs
  that the app already has with other content stops the command before
  anything is written; any other is left alone. `monk add --list`,
  `monk help MODULE [--file PATH]`, `--dry-run`, and `--json` for agents
  and scripts, with exit codes 0 (done), 1 (usage), 2 (a missing choice)
  and 3 (a conflict). A missing choice is asked in a terminal, never
  elsewhere.
- **Redis and WebSocket are modules of their own.** `monk add redis` is for
  any use of Redis (a cache, rate limits). `monk add websocket
  --transport=postgres|redis` writes `config/websocket.rb`, one registry
  (`AppWebSocket::REGISTRY`) over the chosen transport, and the new
  `bin/websocket_server`; the transport is inferred when only one is
  installed. Live uses websocket's registry.
- **Every app ships its tests** (`Rakefile`, `test/test_helper.rb`,
  `test/app_test.rb`), an `AGENTS.md` for coding agents and a `CLAUDE.md`
  importing it; dotenv is in every `Gemfile`.
- **Module routes live in `app/routes/`**, which `app/app.rb` loads; each
  file reopens `class App` (amends ADR 0015). `config/load.rb` is the same
  for every app: it requires each module's config that exists, in a fixed
  order.
- `Monk::Auth.configure(callback_path:)` (default `"/auth/callback"`) and
  `Monk::Auth.login_link(token)`. `Monk::Auth::SendLoginLink`, the job that
  creates and sends a login link, ships with Monk, once auth and jobs are
  both loaded. `log_out!` ends the current session and clears its cookies.
- `Monk::Mail.deliver_later` is defined once `monk/mail` and `monk/jobs`
  are both loaded, in either order; `require "monk/mail/later"` still
  works.
- `<%= monk_head %>` in a layout renders the `<head>` tags of the loaded
  modules (Live's, once `config/live.rb` has configured it).
- `Monk::Assets.mount(prefix, dir)` serves a module's files from the gem
  under `/_monk/`; Monk::Live's browser client is served at
  `/_monk/live/`, so apps no longer copy it.
- `Monk::Live::ALLOW_ALL`, a shareable rule block letting everyone in.
- `Monk::Bin.run(__FILE__) { ... }`: a scaffolded app's `bin/` scripts end
  with what failed and the command that fixes it (Postgres or Redis not
  running, a missing database, refused credentials, an unset setting),
  exit 1, instead of a backtrace.

### Changed

- `monk new`'s `Gemfile` asks for `gem "monkrb", "~> 0.21"`: a new app
  needs this version's APIs (`monk_head`, `log_out!`, `Monk::Bin`), so an
  older monkrb installed on the machine can't satisfy it.
- `JOBS_QUEUES` defaults to `mailers,default` in `bin/jobs`, with or
  without mail.
- `monk add postgres` adds `gem "pg", "~> 1.6"`: 1.6+ installs precompiled
  with its own libpq, so the one `Dockerfile` needs no system packages.
- `config/persistence.rb` loads `Monk::Persistence::Pg::Model`, so an app
  with only Postgres can define models.
- Live's demo is its own files, at `/demo/live`, in development only
  (`--no-demo` to leave it out); it no longer replaces `app/app.rb` and the
  home page.

### Fixed

- `Monk::Log` works before Boot. In `bin/console`, which never boots,
  anything that logged raised on a nil path: `Monk::Mail.deliver` through
  `log://`, a job's `perform`, `Monk::Log.info`. Before Boot the first
  write now works out the same `log/<env>.log` path.

## 0.20.0 - 2026-10-05

### Fixed

- A route that raises now logs why. With no `error` handler for the
  exception, `log/<env>.log` gets `ERROR GET /path raised Class: message`
  and the first 10 backtrace lines; before, only `GET /path -> 500` was
  logged, in development too. An exception an `error` handler takes care
  of logs one `INFO ... (handled)` line.
- `Monk::Persistence::Pg` recovers from a dropped connection (a Postgres
  restart, a failover, `pg_terminate_backend`). Before, every request
  that touched the database answered `500` until the process restarted.
  `checkout` now checks the connection first, about 1 µs when it's
  healthy, and reconnects a dead one. A block is never run twice: a drop
  in the middle of one fails that request, and the next checkout
  reconnects. While Postgres is down, `checkout` raises
  `PG::ConnectionBad` at once.
- `Monk::WebSocket::PgFanout`'s publisher reconnects after a dropped
  connection. Before, every `Monk::Live.patch`/`batch` in that Ractor
  raised `PG::ConnectionBad` from then on, and no open page updated. A
  failed `pg_notify` isn't retried; the client's resync recovers it.
- `Monk::WebSocket::PgFanout`'s `LISTEN` connection reconnects after a
  drop, with backoff (500 ms doubling to 30 s). Before, its Ractor ended
  silently and the WebSocket process never got another process's
  broadcast again. Once listening again it closes every open socket with
  `1011`, so each page reconnects and resyncs the broadcasts it missed. A
  notify that can't be decoded or relayed is logged and skipped instead
  of ending the listener.
- `Monk::WebSocket::RedisFanout`'s subscriber resubscribes after Redis
  drops its connection, the same way `PgFanout`'s `LISTEN` does now:
  backoff, then every open socket closed with `1011` so pages resync.
  Before, it ended silently. A message without an origin separator is
  logged and skipped; it used to reach sockets as `nil`.
- `Monk::WebSocket::Connection#close` called from a thread other than the
  handler's (a relay, the `reverify_interval` check) could leave the
  socket open, so the client never saw the close. It now shuts the
  socket down; `Server.serve` closes it.

- `Monk::Persistence::Pg` connections and `PgFanout`'s publisher get
  `connect_timeout: 5` unless the app sets one, so a reconnect to a host
  that doesn't answer fails instead of waiting indefinitely.
- A WebSocket socket's own connections are closed when the socket ends:
  its Postgres connection (`authenticate:` without `db_pool:`, or a
  handler that queries) and a `PgFanout`/`RedisFanout` publisher (a
  handler that broadcasts). Before, they stayed open until the garbage
  collector happened to run, which a mostly idle server may not do for a
  long time, so closed pages kept counting against Postgres's
  `max_connections`. New: `Monk::Persistence.disconnect_all` closes every
  connection the calling Ractor opened, and `PgFanout.disconnect_publisher`
  / `RedisFanout.disconnect_publisher` its publisher; `Server.serve` calls
  them as each socket ends.
- `monk new --postgres` writes `db/migrate/.keep`. The directory was
  created empty, and git doesn't keep an empty directory, so a fresh
  clone of the app had no `db/migrate/`.
- An app scaffolded without `--auth` and without `--live` crashed at boot
  in `bin/websocket_server` (`authenticate must be false, true or
  :optional, got nil`). The template now passes `false`; fix an existing
  app's line to `authenticate = !!(defined?(Monk::Auth) && Monk::Auth.config)`.
- A `checkout` block that ran a raw `BEGIN` and raised no longer leaves
  its transaction open for the next checkout in that Ractor: it's rolled
  back.

### Added

- `monk new --auth` checks WebSocket sessions through a pool:
  `config/auth.rb` declares `Monk::Persistence::Pg.pool(:auth, size: 4)`,
  and both `bin/websocket_server` templates start it and pass
  `db_pool: :auth`. A new app's WebSocket process holds 4 connections
  however many pages are open, instead of one per open page.

- Connection pools for Ractors that shouldn't each hold a connection
  (`docs/guides/persistence.md`, "Pools"): `Monk::Persistence::Pg.pool(:auth,
  size: 4)` declares one, `start_pools!(:auth)` starts it in the process that
  uses it, and `pool(:auth).call(Contacts, :include?, owner, email)` runs that
  method in one of its worker Ractors, from any Ractor. Errors keep their
  class (`rescue PG::UniqueViolation` works), calls time out, a full queue
  refuses calls, dying workers are replaced, and `call_async` doesn't wait.
  `Monk.boot` lists running pools.
- `Monk::WebSocket::Server.new(db_pool:)` checks sessions through a pool:
  open sockets no longer hold a Postgres connection each (1,000 sockets on
  4 connections).
- `Monk::Live.authorize(..., db_pool:)` runs a rule in a pool.
- `Monk::WebSocket::PgFanout.new(registry, db_pool:)` publishes through a
  pool of size 1: one publishing connection per process, and
  `Monk::Live.patch` no longer waits for (or raises because of) Postgres.
- `Monk::WebSocket::Registry#close_all(code, reason)` closes every
  registered connection's socket with that code, through a
  `Monk::WebSocket::CloseRequest` sent to each port.

## 0.19.0 - 2026-10-01

### Fixed

- `Monk::WebSocket::Server#run` stops on `TERM` as it does on Ctrl-C: it
  stops accepting and returns, so `bin/websocket_server` exits 0 on
  `docker stop` and deploys instead of being ended by the signal (exit
  143). Open sockets are still dropped without a close frame; see
  `docs/guides/websocket.md`, "Stopping and restarting", which also warns
  what other clients have to handle.
- `monk_live.js` jitters its reconnect delay (50%–150% of the backoff), so
  the pages that lose their socket together on a WebSocket restart don't
  all reconnect and refetch at once. An existing app has a copy of the
  client in `public/js/monk_live/`: copy `lib/monk/live/client/` over it
  again to get this.

### Added

- `Monk::WebSocket::Server.new(authenticate: :optional)`: a connection
  with a valid session gets its subject, and one without (none, revoked or
  expired) comes in anonymous instead of getting a `401`. The handler
  decides what an anonymous connection may do; under `Monk::Live`, the
  topic rules (`anonymous: true`). The `Origin` check covers cookies, as
  under `true`, and anonymous connections that send an `Origin`.
  `reverify_interval:` works with it, for connections that have a session.
  `monk new --auth --live`'s `bin/websocket_server` uses it, so the demo
  updates for visitors too, and SETUP.md explains who gets which topics.
  The plain chat `bin/websocket_server` keeps `true`. See
  `docs/design/websocket.md`, "Anonymous connections".

### Changed

- `monk new` lays the app out under `app/`, by role (ADR 0015):
  `app/app.rb` holds `class App` and its routes, templates are in
  `app/views/`, and every role directory is created with a `.keep`:
  `app/models`, `presenters`, `helpers`, `mailers`, `broadcasts`, `jobs`.
  `config.ru` is the same three lines for every flag set, and the new
  `config/load.rb` requires the settings and each enabled module's config,
  then loads `app/` by role. It never boots the app. `bin/jobs`,
  `bin/console` and the generated test helper require it too. `--auth`'s
  magic-link sender moves from `config/auth.rb` to
  `app/mailers/app_mailer.rb` and is renamed `AppMailer::MAGIC_LINK`;
  `config/auth.rb` requires that file itself. `config/jobs.rb` no longer
  loads the job classes. The generated SETUP.md's test helper loads and
  boots the app, with a sample request test. `docs/guides/scaffolding.md`,
  "Where code goes", says what goes in each directory.
  **An 0.18 app keeps working as it is.** To move it to the new layout:
  1. `git mv views app/views` and `git mv jobs app/jobs`; create the other
     role directories you want.
  2. Move `class App` and its routes from `config.ru` into `app/app.rb`,
     and change `views "views"` to `views "app/views"`.
  3. Create `config/load.rb`: the `require_relative` lines `config.ru` had
     for `config/*` (without the `config/` prefix), then the loop over
     `app/` roles from a freshly generated one. Make `config.ru`
     `require_relative "config/load"`, `require_relative "app/app"`,
     `run Monk.boot(App)`.
  4. Remove the `Dir[...]` loop from `config/jobs.rb`. In `bin/jobs`,
     replace its config requires with `require_relative "../config/load"`
     and point `Monk::Views.root` at `../app/views`. Do the same in
     `bin/console`.
  5. Optional: move `AppMailer` from `config/auth.rb` into
     `app/mailers/app_mailer.rb` and `require_relative` it from
     `config/auth.rb`.
- **Breaking:** `Monk::WebSocket::RedisFanout` and `PgFanout` no longer
  subscribe when built. The process that holds sockets calls `#listen!`
  once at boot: `Monk::Live.listen!`, or `REGISTRY.listen!` for plain
  `Monk::WebSocket`. Publish-only processes (`bin/server`, `bin/jobs`,
  `bin/console`) then hold no idle subscriber connection. `#listen!`
  returns once the subscription is in effect and raises
  `Monk::WebSocket::ListenError` if Redis or Postgres can't be reached.
  `#register` before `#listen!` raises
  `Monk::WebSocket::NotListeningError`. `Registry#listen!` is a no-op, so
  the same line works with either. The scaffolded `bin/websocket_server`
  calls it. **To upgrade**, add `Monk::Live.listen!` (or
  `REGISTRY.listen!`) to your `bin/websocket_server` before
  `server.run`. See `docs/design/websocket.md`, "Who listens".

## 0.18.0 - 2026-09-29

### Added

- `Monk::Jobs` (`require "monk/jobs"`): background jobs on Postgres, with
  no other dependency. A job is a `Monk::Job` subclass with
  `self.perform` and optional `queue`, `priority`, `max_attempts` and
  `timeout` settings, enqueued with `SendReceipt.enqueue(*args, wait:,
  at:, conn:)`. Args must be plain JSON values, checked at enqueue.
  `conn:` enqueues inside the app's own transaction. The queue is a narrow
  state table plus a payload table, claimed with `FOR UPDATE SKIP
  LOCKED`: ADR 0013 records the design and the benchmarks that chose it
  over one wide table and over Solid Queue's split.
  `Monk::Jobs::Runtime` (`require "monk/jobs/runtime"`) is the job
  process. It runs a supervisor and a pool of worker Ractors, retries
  failures with backoff, keeps jobs that run out of attempts as failed
  (`Monk::Jobs.retry_failed`/`discard_failed`), and releases the jobs of
  dead workers and dead processes. On `TERM` it finishes the jobs in hand
  first. Delivery is at-least-once. For tests, `Monk::Jobs.drain!` runs
  every due job in its own Ractor, and `Monk::Jobs.clear!` empties the
  queue (test environment only). See `docs/guides/jobs.md`.
- `monk new --jobs` (implies `--postgres`): `config/jobs.rb`, a demo
  `HelloJob` with a `POST /jobs/hello` route, `bin/jobs`, the queue's
  migration, `JOBS_WORKERS`/`JOBS_QUEUES` in `.env`, and `SETUP.md`
  steps for running and testing jobs.
- `Monk::Mail.deliver_later` (`require "monk/mail/later"`): `deliver`'s
  arguments plus `wait:`/`at:`/`conn:`, sent from a job on the `mailers`
  queue. The message is checked when called, so bad input raises there.
  Temporary failures are retried, while a refusal the server made final
  (SMTP 5xx, refused credentials) fails the job at once as the new
  `Monk::Mail::PermanentDeliveryError`, a `DeliveryError`. `deliver` is
  unchanged. See ADR 0014.
- `never_retry *error_classes` on `Monk::Job`: errors that fail a job at
  once instead of spending its remaining attempts.
- `monk new` prints the flags it resolved: which ones another flag turned
  on, and why (`--postgres (needed by --auth, --jobs)`), and which pairs
  change what gets generated. `monk --help` and the scaffolding guide
  state the rule behind it: a flag is implied when there's only one right
  answer, and required when there's a real choice (`--live`'s transport).
- `monk new --auth --jobs` adds `jobs/send_login_link.rb`, which creates
  the login token and sends the link inside the job, so the raw token is
  never stored in the queue. With mail, `--jobs` also loads
  `deliver_later` and serves the `mailers` queue first.

### Fixed

- `json` and `jsonb` columns read through `Monk::Persistence::Pg` (raw
  queries and `Model` alike) raised `ArgumentError: unknown keyword:
  quirks_mode`. pg 1.6.3's JSON decoder passes that keyword to
  `JSON.parse`, and json 3 removed it. Monk's connections now decode
  `json`/`jsonb` with their own decoder, keeping pg's other default
  types.
- The sample test `SETUP.md` gives a `monk new --postgres` app (without
  `--auth`) failed as written: it expected `SELECT 1` to return the
  String `"1"`, but Monk's connections decode it to the Integer `1`.

## 0.17.0 - 2026-09-26

### Added

- `Monk::Mail` (`require "monk/mail"`): text and/or HTML email, sent
  synchronously from inside whichever worker Ractor serves the request.
  The `mail` gem, and so Action Mailer, raises `Ractor::IsolationError`
  there, so Monk builds the MIME itself: multipart/alternative, UTF-8,
  base64 bodies, RFC 2047 headers, and header-injection checks on every
  address and subject. `Monk::Mail.configure(url:, from:)` takes one
  `MAIL_URL` (`smtp://`, `smtps://` or `log://`), parsed and sealed at
  boot; an unset one means `log://` in development and a boot error
  elsewhere. `Monk::Mail.deliver(to:, subject:, text:, html:, ...)` sends.
  SMTP needs the app's own `gem "net-smtp"`. No attachments, inline
  images or bulk sending. See `docs/guides/mail.md` and ADR 0012, which
  reverses the earlier "email stays outside the framework" decision.
- `Monk::Mail.render(template, **locals)`: renders a view (e.g.
  `views/mail/magic_link.erb`) to the `html:` String, locals only, no page
  layout, callable from any worker Ractor after boot.

- `monk new --mail`: scaffolds `Monk::Mail` on its own, no Postgres needed:
  `config/mail.rb` (required by `config.ru`), `gem "net-smtp"`, `MAIL_FROM`
  in the env files, `MAIL_URL=log://` in `.env.test`, and a SETUP.md whose
  test helper loads `.env.test` before `config/mail`.

### Changed

- **`monk new --auth` now sends the magic link by email**, and implies
  `--mail` the same way it implies `--postgres`. On top of `--mail` it
  adds `views/mail/magic_link.erb` and a working `AppMailer::DELIVER` wired into
  `config/auth.rb`'s `deliver:`. `.env.test` sets `MAIL_URL=log://`; in
  development an unset `MAIL_URL` prints the message to the console
  (`log_dev_link`'s line and QR code still appear); elsewhere it must be
  set, or the boot fails.

## 0.16.0 - 2026-09-24

### Added

- `Monk::WebSocket::PgFanout`: a Postgres `LISTEN`/`NOTIFY`-backed
  alternative to `RedisFanout`, implementing the identical
  `#register`/`#unregister`/`#count`/`#broadcast` interface, for an app
  that already runs Postgres and doesn't need Redis as a second
  dependency. Caps a single broadcast at just under 8000 bytes
  (Postgres's own `NOTIFY` limit) and, unlike `RedisFanout`, has no
  horizontal-scaling story for many WS processes or a hot topic.
  `monk new --live --postgres` (without `--redis`) wires it automatically,
  reusing the app's existing `DB_*` settings — no new configuration, no
  Redis to run. See `docs/design/live-pg-fanout.md` and
  `docs/history/plan-live-pg-fanout.md`.

### Changed

- **`monk new --live` no longer silently defaults to Redis.** It now
  requires `--redis` or `--postgres` explicitly, raising
  `Monk::AmbiguousLiveTransportError` with neither — there's no way to
  tell which cross-process transport an app actually has available, so
  guessing would be as likely to hand back a template that can't connect
  as one that can. A script that ran `monk new my_app --live` needs
  `--redis` added to keep the previous behavior.

## 0.15.1 - 2026-09-24

### Fixed

- ERB templates with a non-ASCII string literal inside Ruby code (e.g.
  `<%= ok ? "✓" : "✗" %>`) no longer render as `ASCII-8BIT` and drag the
  whole page — layout and other locals included — down with them. The
  compiled template source is now retagged with the encoding
  `ERB::Compiler#compile` returns instead of dropping it.

### Added

- `docs/ai_usage_disclaimer.md`, linked from the README.
- `docs/history/deployment-options.md`: analysis of hosting options for
  Postgres, Redis, and SMTP.

## 0.15.0 - 2026-09-22

### Changed

- **Published to RubyGems as `monkrb`**: the `monk` name on rubygems.org
  belongs to an unrelated, long-abandoned gem, so the gemspec is renamed
  `monk.gemspec` -> `monkrb.gemspec` with `spec.name = "monkrb"` — the code
  namespace and `require "monk"` are unchanged. Added `source_code_uri`,
  `changelog_uri`, `bug_tracker_uri`, and `rubygems_mfa_required` gemspec
  metadata. `monk new`'s scaffolded `Gemfile` now declares `gem "monkrb",
  require: "monk"` instead of `gem "monk"`. `docs/guides/deploying.md` and
  the README's Quick Start (`gem install monkrb`) updated to match.
- README's Status paragraph no longer points at issue #19 as the living
  roadmap (closed, empty backlog) and now lists deployment support and the
  RubyGems release among what's done.

## 0.14.0 - 2026-09-22

### Added

- `Monk::Auth.configure(secure:)` (default `true`): set `false` to omit the
  `Secure` flag from the session and CSRF cookies, so login works over plain
  `http://` (Safari drops `Secure` cookies there). The `monk new --auth`
  scaffold sets it to `!Monk.env.development?`.
- `Monk::Auth.configure(deliver:)` and `Monk::Auth.deliver_link(email:,
  link:, token:)`: a single call for an app's login route to send the magic
  link, picking the configured `deliver:` callable when set, falling back to
  `Monk::Auth.log_dev_link` in development, and raising
  `Monk::MissingAuthDeliveryError` otherwise instead of silently doing
  nothing. `deliver:` must be Ractor-shareable, same constraint as a route
  block. See `docs/guides/auth.md`, "Sending the magic link".
- `monk new` scaffolds a `Dockerfile` and `.dockerignore` into every app
  (two-stage build, no compiler needed since `kino` ships as precompiled
  platform gems). `--postgres`/`--auth` swap in a variant that adds
  `libpq-dev`/`libpq5` for the `pg` gem's native extension. Default `CMD`
  runs `bin/server --bind 0.0.0.0` on port 9292; run the same image with
  `bin/websocket_server` as the command for the WebSocket process. See
  `docs/guides/deploying.md`.
- `config/settings.rb` (every `monk new` app) declares a `public_url`
  setting, this app's own trusted origin (`PUBLIC_URL` env var, default
  `http://localhost:9292`). `--auth`'s magic link, `--live`'s `live_ws_url`,
  and `bin/websocket_server`'s `WS_ALLOWED_ORIGINS` now all default from it
  instead of three separately hardcoded values that could drift out of
  sync — setting `PUBLIC_URL` alone keeps them consistent. `live_ws_url`
  defaults to the direct `ws://localhost:9293` port in development, or a
  `wss://`/`/ws` path under `public_url` outside it, matching the
  reverse-proxy routing `docs/guides/deploying.md` section 3 sets up. See
  `docs/guides/live.md`, "Running it".

### Fixed

- `docs/guides/deploying.md`'s Fly.io Dockerfile snippet ran the app's HTTP
  server on port 9293 — colliding with `WS_PORT`'s own default of 9293 for
  the separate WebSocket process. Corrected to 9292, matching `bin/server`'s
  actual default.
- `docs/guides/deploying.md`'s "Before the first build" claimed a
  Mac-generated `Gemfile.lock` only lists `arm64-darwin` and needs
  `bundle lock --add-platform` before a Linux build. Verified false for
  this project's pinned toolchain (Ruby 4.0.6/Bundler 4.0.16): a plain
  `bundle install` already resolves and locks every compatible platform.
  Removed the now-incorrect instruction.

## 0.13.0 - 2026-09-21

### Added

- **`Monk::Live`** (`require "monk/live"`, opt-in): push server-rendered HTML
  to open browser tabs. `Monk::Live.patch/append/prepend/remove/batch`
  render a `Monk::Views` partial once and broadcast it (through a
  `Monk::WebSocket::Registry`, or a `RedisFanout` across processes) to a
  topic's subscribers; `Monk::Live::HANDLER` serves the sockets, with
  deny-by-default `Monk::Live.authorize` rules; the `live_topic` view helper
  marks what a page subscribes to; and a browser runtime (shipped in the gem,
  `Monk::Live.client_dir`, vendoring idiomorph for the DOM morph) applies
  patches while keeping focus and typed text, reconnects, and re-syncs by
  refetching the page. See `docs/guides/live.md`.
- **`monk new APP --live`**: scaffolds a Monk::Live demo (a counter whose
  open tabs update together). Implies `--redis`.

### Fixed

- **`Monk::WebSocket::Frame.encode` raised `Encoding::CompatibilityError` for
  any UTF-8 text containing non-ASCII characters** (`"caffè"`, `"☃"`, an
  emoji): the frame header is a BINARY string holding a non-ASCII byte and
  can't be concatenated with such a payload. Only ASCII text and BINARY
  payloads (which is all a client message ever is, so echoing chat worked)
  were sendable. The payload is now sent as bytes. Found by the Monk::Live
  cross-process tests, where a fragment with an accent silently never
  arrived.

### Changed

- **Docs reorganized**: plans, notes and one-off analyses moved to
  `docs/history/`, usage guides to `docs/guides/`, design docs to
  `docs/design/`; the README Status now states the project is pre-1.0.

## 0.12.5 - 2026-09-18

### Added

- **`Monk::Auth.log_dev_link(link, subject: nil)`** (`lib/monk/auth.rb`):
  in development only, prints a magic link to stdout and the dev log, plus a
  scannable QR code beneath it when the app's own Gemfile includes the
  optional `rqrcode` gem. A no-op outside development.

### Fixed

- **`log_dev_link`'s QR code raised `Ractor::IsolationError` inside a worker
  Ractor**: `rqrcode` has unfrozen lookup-table constants that can't be read
  from a non-main Ractor. `Monk::Auth` now walks the `RQRCode` /
  `RQRCodeCore` constants at boot and makes them shareable.
- **`log_dev_link`'s QR code was too big for the terminal**: `as_ansi` spends
  two columns and one line per module. It is now rendered with half-block
  characters (two module rows per line, one column per module, black on white
  so it stays scannable on dark terminals) at error-correction level `:l`,
  roughly a quarter of the previous area.

## 0.12.4 - 2026-09-17

### Fixed

- **Test suite still printed `Warning: no type cast defined for type
  "regclass"...` on every migrator test** (`test/persistence_migrator_test.rb`):
  `SELECT to_regclass('widgets')` returns a `regclass`-typed column, and
  `lib/monk/persistence/pg.rb`'s `PG::BasicTypeMapForResults` has no
  decoder registered for it, so the `pg` gem warns once per call and falls
  back to the raw string. Added `PersistenceTestHelpers#table_exists?`
  (`test/test_helper.rb`) — the same `information_schema.tables` check
  `Migrator#ensure_schema_migrations_table` and `#drop_table_if_exists`
  already use, which never touches `regclass` at all — and replaced every
  `to_regclass` assertion with it.

## 0.12.3 - 2026-09-17

### Fixed

- **Ctrl+C with no live connections open still printed an unrescued
  `Interrupt` stack trace** (`lib/monk/websocket/server.rb`): 0.12.1 only
  rescued `Ractor::ClosedError` in `Registry#ask`, which guards a
  connection's cleanup racing the registry Ractor's teardown -- a
  different failure point from this one. `Server#run`'s accept loop
  itself never rescued Ctrl+C's default `Interrupt`, raised in whatever
  thread is blocked in `TCPServer#accept` -- unrescued, that's an
  unhandled exception with a backtrace, even though stopping the server
  this way is normal and intended. `#run` now rescues `Interrupt` around
  the loop and closes the `TCPServer`.

## 0.12.2 - 2026-09-17

### Fixed

- **Test suite printed a "method redefined" warning per view per test file**
  (`lib/monk/views.rb`): `Views.method_name_for` deliberately reuses the
  same compiled method name across repeated boots of the same template
  path (so a second `.freeze!` in one process redefines in place rather
  than growing new method names forever), but Ruby warns on every `def`
  that overwrites an existing method unless the old one was explicitly
  removed first. `Views.compile` now calls `Compiled.remove_method` ahead
  of the redefinition it already intends, silencing the warning without
  changing behavior.
- **Test suite printed a Postgres NOTICE ("table ... does not exist,
  skipping") on nearly every test** (`test/test_helper.rb` and the
  persistence/auth/migrator tests): every test's `teardown` already drops
  its own tables, so the *next* test's `DROP TABLE IF EXISTS` setup call
  almost always hits the non-existent case. Added
  `PersistenceTestHelpers#drop_table_if_exists`, which checks
  `information_schema.tables` first and only issues `DROP TABLE` when the
  table is actually there — the same dodge `Migrator#
  ensure_schema_migrations_table` already uses for `CREATE TABLE IF NOT
  EXISTS`'s NOTICE, in the other direction. Replaced every raw `DROP TABLE
  IF EXISTS` in the test suite with it.

## 0.12.1 - 2026-09-17

### Fixed

- **Ctrl+C with live WebSocket connections open printed an unrescued
  `Ractor::ClosedError` stack trace** (`lib/monk/websocket/registry.rb`):
  `Registry#ask` (backing `register`/`unregister`/`broadcast`/`count`)
  sends to the registry's own dedicated Ractor with no guard, unlike
  `Registry#broadcast`'s inner loop, which already rescues
  `Ractor::ClosedError` per-port for the same class of shutdown race
  (with a comment describing exactly this). On SIGINT, Ruby tears down
  Ractors with no defined order; if the registry's Ractor is gone before
  a connection's `Server.serve`-ensure cleanup calls `unsubscribe!` ->
  `unregister` -> `ask`, the send raises unrescued and `report_on_exception`
  prints it. Harmless — the process is already exiting, no message loss
  or leaked state — but noisy. `#ask` now rescues `Ractor::ClosedError`
  and returns `nil`, which every caller here already ignores or only
  reads while the registry is known to be alive.

## 0.12.0 - 2026-09-17

### Added

- **Timestamps on every log line** (`lib/monk/log.rb`, `lib/monk/base.rb`):
  both the per-request access line (`Base#log_request`, to `$stdout` and
  `log/<env>.log`) and the app-level `Monk::Log.debug`/`.info`/`.warn`/
  `.error` lines now lead with a UTC, millisecond-precision ISO 8601 stamp
  (`2026-09-17T14:32:01.123Z GET /hello -> 200 (1.2ms)`,
  `2026-09-17T14:32:01.456Z WARN payment retried`), via a single
  `Monk::Log.timestamp` used by both call sites so the two log lines stay
  in the same format. `Time.now` needs no Ractor-shareability handling —
  it returns a fresh, unshared value on every call — so this added no new
  boot-time freezing concerns.

## 0.11.3 - 2026-09-15

### Fixed

- **`Monk::Log.info`/`debug`/`warn`/`error` raised `Ractor::IsolationError`
  from a worker Ractor** (`lib/monk/log.rb`): the level methods were
  defined via `define_method(&block)`, and a method backed by a Proc
  closure can't be called from a Ractor other than the one that defined
  it — `Environment`'s own comment already warns against exactly this
  pattern (found there first, for `MONK_ENV_VALUES`), but `Log`'s level
  methods didn't follow it. Kino runs each request in a worker Ractor, so
  every call from request-handling code hit this. Replaced with four
  plain `def` methods, same fix as `Environment`. Fixing that surfaced a
  second bug behind it: `Settings::LOG_LEVEL_VALUES` (aliased as
  `Log::LEVELS`, read on every `#enabled?` call) was only shallow-frozen
  via `Array#freeze`, which doesn't freeze the strings inside and so
  isn't Ractor-shareable either — switched to `Ractor.make_shareable`.
  Found via `monk_talk`'s real usage, not by inspection.

## 0.11.2 - 2026-09-15

### Fixed

- **`monk new --postgres`'s generated `.env` was silently never loaded**
  (`lib/monk/scaffold.rb`): `.env`/`.env.test` have shipped with real
  values since 0.11.0, but `dotenv` stayed commented out in the `Gemfile`,
  so `config/settings.rb`'s `require "dotenv/load"` never actually ran —
  `bin/setup_db` and friends fell straight back to
  `config/persistence.rb`'s own `ENV.fetch` defaults instead of the
  app-specific values `.env` was written to provide. `--postgres` now
  uncomments `gem "dotenv"` in the `Gemfile` too. Found the same way as
  0.11.0/0.11.1 — generating a real app and following its own `SETUP.md`,
  not by inspection.
- **`--redis` alone (no `--postgres`) had none of the above** — no `.env`
  at all, so `REDIS_URL` had to be exported by hand for
  `bin/websocket_server`'s fan-out to turn on. `write_env_files!` and the
  `dotenv` fix above now both run whenever `@postgres || @redis`, not just
  `@postgres`; `write_env_files!` only adds the Postgres lines when
  `@postgres` is actually set, and skips writing `.env.test` entirely when
  it would end up empty (true for `--redis` alone, since `REDIS_URL` is
  deliberately never written there anyway — only a test that actually
  exercises `RedisFanout` needs it). `SETUP.md`'s base-skeleton content
  (also covers `--redis`-only apps) now describes the real `.env`/`dotenv`/
  Redis-container setup instead of telling you to export `REDIS_URL`
  inline. Verified end-to-end: a fresh `--redis`-only app's
  `bin/websocket_server` printed `redis fan-out: on` against a real Redis
  with zero manual exports, purely from the generated `.env` + `dotenv`.

## 0.11.1 - 2026-09-15

### Fixed

- **`monk new` now generates `SETUP.md` for every flag combination, not
  just `--postgres`** (`lib/monk/scaffold.rb`, `exe/monk`): 0.11.0's
  `SETUP.md` generation was gated behind `@postgres`, so the base skeleton
  and `--redis`-only apps got no setup instructions at all, despite both
  still having a real first dev step (`bin/server`) and an unscaffolded
  test framework to wire up. `setup_md_content` now branches on
  `@postgres` between the existing Postgres-oriented walkthrough and a new
  lightweight one for base/`--redis`-only apps — no database/container/
  migration steps, and a Minitest smoke test against `Monk::Settings`
  instead of `Persistence::Pg`, since `config.ru`'s `class App` lives
  inline in a rackup file with nothing else standalone-requirable to test
  yet.
- **README Quick Start's `bundle exec rake test` line**: a plain
  `monk new my_app` (no flags) has never scaffolded a `Rakefile` or
  `test/` directory, so that command has been broken since it was first
  written (#36) — unrelated to the `SETUP.md` fix above, but caught and
  fixed alongside it.

## 0.11.0 - 2026-09-15

### Added

- **`monk new --postgres` now wires the generated app together instead of
  just dropping files next to each other** (`lib/monk/scaffold.rb`,
  `exe/monk`): previously `config.ru` never required `config/persistence.rb`
  or `config/auth.rb` at all, so a freshly scaffolded HTTP process never
  actually registered a database connection unless you edited `config.ru`
  by hand.
  - `config.ru` now gets `require_relative "config/persistence"` (or
    `"config/auth"` under `--auth` — `config/auth.rb` itself
    `require_relative`s `persistence`) appended right after the settings
    require, before `class App`.
  - `.env`, `.env.test`, and a tracked `.env.example` are generated with
    `DB_NAME` derived from the target directory name
    (`APP_NAME_development`/`APP_NAME_test`), instead of relying on the
    generic `app_development` fallback baked into `config/persistence.rb`'s
    own `ENV.fetch` — every scaffolded app used to default to that same
    literal name, risking collisions between separate local apps sharing
    one Postgres instance. `--auth` adds a placeholder `AUTH_SECRET` to all
    three files; `--redis` adds a placeholder `REDIS_URL` to `.env`/
    `.env.example` only, deliberately not `.env.test` — only a test that
    actually exercises `RedisFanout` needs it.
  - A generated `SETUP.md`, tailored to the exact flags passed, walks
    through dev setup (reusing or starting Postgres/Redis containers,
    creating the database, running migrations, booting `bin/server`/
    `bin/websocket_server`) and then test setup, including the minimum
    Minitest wiring (`test/test_helper.rb`, a `Rakefile`, one real smoke
    test) since `monk new` still scaffolds no test framework itself.

## 0.10.0 - 2026-09-09

### Added

- **`Monk::Log` level methods** (`lib/monk/log.rb`, #46): `.debug`/`.info`/
  `.warn`/`.error` for app-level logging, each writing one `LEVEL message`
  line to the existing `log/<env>.log` when at or above the configured
  threshold, a no-op otherwise. Distinct from `#write`, `Log`'s existing
  unconditional per-request access-log line, which no threshold gates.
- **`LOG_LEVEL` setting** (`lib/monk/settings.rb`, #46): a new
  `Settings`-backed key, implicit like `MONK_ENV` (no app `configure`
  call needed), one of `debug`/`info`/`warn`/`error` (`info` default),
  validated at `Boot` and resolved once into `Log`'s threshold rather
  than read per call.

## 0.9.0 - 2026-09-09

### Added

- **WebSocket cross-process fan-out over Redis** (`Monk::WebSocket::RedisFanout`,
  `lib/monk/websocket/redis_fanout.rb`, #43): wraps a `Registry` with the
  identical `#register`/`#unregister`/`#count`/`#broadcast` interface, so
  swapping which object a connection holds is the only change an app
  makes. `#broadcast` still delivers to this process's own `Registry`
  directly (same latency and reliability as a plain `Registry`, even if
  Redis is briefly down) and publishes to Redis so sibling
  `Monk::WebSocket::Server` processes relay it to their own connections;
  every publish carries a per-instance origin id so a process's own
  publish, echoed back to it over Redis, is dropped instead of delivered
  twice. Chosen over Postgres `LISTEN`/`NOTIFY` — no payload cap, higher
  throughput, and the `redis` gem's pub/sub client is Ractor-ready.
- **`monk new` scaffolds `bin/websocket_server` unconditionally, plus a new
  `--redis` opt-in** (#43): unlike `--postgres`/`--redis`, plain WebSocket
  needs no external service, so it isn't gated behind a flag — every
  scaffolded app gets a working `bin/websocket_server` (a single `:chat`
  broadcast channel) that adapts at boot instead: `authenticate: true`
  automatically if `--auth`'s `config/auth.rb` is present, `RedisFanout`
  instead of a plain `Registry` automatically if `REDIS_URL` is set.
  `--redis` (`monk new my_app --redis`) is fully independent of
  `--postgres`/`--auth` and adds only a `Gemfile` line — there's no
  `config/redis.rb`, since `REDIS_URL` is read directly the same way
  `WS_PORT`/`WS_ALLOWED_ORIGINS` already are.

### Fixed

- **`RedisFanout` wasn't actually usable the way it needed to be** (#43),
  found by running it against a real Redis rather than trusting the
  design: it held a live `Redis` client directly on an unfrozen instance
  and never called `freeze`, so it wasn't `Ractor.shareable?` at all
  (`Ractor::IsolationError` the moment a connection Ractor read it from a
  module constant, the same way `Registry` already is); `CHANNEL_PREFIX`
  was an unfrozen String constant, hit by the same error from inside the
  subscriber Ractor; and the subscriber recovered a Redis channel name as
  a String and broadcast with it directly, silently landing on a
  different `Hash` key than the Symbol every real caller registers under
  — `#broadcast` returned `true` while delivering to nobody. Fixed with a
  lazy, per-Ractor publisher (mirrors `Monk::Persistence::Registry`),
  `freeze` at the end of `#initialize` (mirrors `Registry`), and `.to_sym`
  on the recovered channel name.

## 0.8.0 - 2026-09-07

### Added

- **`Base.resources`** (experimental, `lib/monk/base.rb`, #35): registers
  the seven conventional REST routes (index/new/create/show/edit/update/
  destroy) for a resource in one call, each dispatching to
  `controller.new(context).public_send(action)`. Built entirely on the
  existing `get`/`post`/`put`/`patch`/`delete`, so it doesn't touch
  routing, dispatch, or `freeze!` — purely additive.
- **File-based request logging** (`lib/monk/log.rb`, #34): every request
  now appends a line to `log/<env>.log`, Rails-style (development/test/
  staging/production each get their own file), unconditionally across
  all environments. The existing `$stdout` echo (with its per-line
  flush) stays gated to development, unchanged.
- **`--auth` scaffold opt-in** (`monk new my_app --auth`, #36): scaffolds
  `config/auth.rb` and a migration creating the `login_tokens`/`sessions`
  tables `Monk::Auth` needs. Implies `--postgres` — Auth is
  Postgres-only, so this always brings the persistence scaffold with it.
- `monk new` now also scaffolds `bin/server` and a project `.gitignore`
  (`/log/`, `.env`/`.env.*`, keeping `.env.example`) as part of the base
  skeleton.
- **`Pg::Model.where`**: accepts comparison operators (`gt:`/`gte:`/
  `lt:`/`lte:`/`ne:`) and `column: [v1, v2]` for `IN`, plus a trailing
  options `Hash` for `order:`/`limit:` — previously equality-only. `OR`
  stays out of scope; composite conditions still need a raw `Pg.checkout`
  block.
- **`Pg::Model.find_all`/`.create_all`**: `find_all(ids)` does one
  `SELECT ... WHERE id IN (...)` round trip, returning rows positionally
  matched to `ids` (`nil` for any missing, consistent with `find`).
  `create_all(rows)` does one multi-row `INSERT ... VALUES ...
  RETURNING *`; every row must share the same set of keys.
- **WebSocket `Server` heartbeat and reverification** (#39, #40):
  `ping_interval:` spawns a per-connection thread sending an unsolicited
  ping on that cadence, so a spec-compliant client's automatic pong
  resets a reverse proxy's idle timer even on an otherwise-idle browser
  connection. `reverify_interval:` (requires `authenticate: true`)
  re-runs `Monk::Auth.verify` against the same credential on that
  cadence and closes the connection (RFC 6455 code 1008) the moment
  verify comes back `nil`. Both default to `nil` (off).
- **WebSocket `Connection` fragmentation reassembly and a payload cap**
  (#41): `#read` now reassembles a fragmented message (`fin: false`
  starts it, opcode `0x0` continues it, `fin: true` ends it) instead of
  returning the first fragment as if it were the whole message, closing
  with 1002 on an out-of-sequence fragment. `max_payload_size:` (1 MiB
  default, always on) rejects any single frame — or a fragmented
  message's reassembled total — over the cap with 1009, checked before
  ever attempting to buffer it.
- `Monk.boot` now logs a startup line reporting the running environment,
  route count, and (only when actually configured) `auth=on` and which
  `Persistence::Registry` backends have registered connections;
  `Persistence::Registry` gained a public `#names` reader backing that.

### Fixed

- **WebSocket `Registry#broadcast`** (#38): a port that closed without
  ever going through `#unregister` (e.g. its owning connection Ractor
  died first) raised `Ractor::ClosedError` unguarded inside the
  registry Ractor's own loop, killing delivery for every key in the
  whole process, not just the dead connection's one. `#broadcast` now
  skips a closed port, keeps delivering to the rest of that key's
  subscribers, and drops the dead port so it isn't retried.

### Changed

- **Error classes reorganized by subsystem** (#42): each subsystem's
  error classes now live in a single `errors.rb` next to the code that
  raises them (`auth/`, `persistence/`, `persistence/pg/`, `websocket/`),
  rather than 19 one-class-per-file error files at the `lib/monk/` root.
  Errors shared by single-file subsystems (settings, views/templates,
  scaffold, Ractor-sharing) land in a shared `lib/monk/errors.rb`.

## 0.7.0 - 2026-09-05

### Added

- **Settings** (`lib/monk/settings.rb`, #32): `Monk::Settings.configure`
  declares required/optional keys via a small DSL; `Settings[:key]` reads
  each key's value from `ENV` (uppercased name) or its default.
  Declaring the same key twice, or reading one nobody declared, raises a
  precise error (`DuplicateSettingError`/`UnknownSettingError`) instead
  of silently overwriting or returning `nil`. Joins `Monk.freeze_hooks`:
  `Base#freeze!` validates every required key is present and freezes the
  resolved values into a `Ractor.shareable?` snapshot
  (`MissingSettingError` otherwise; `SettingsFrozenError` on a
  post-Boot `#configure`). `Context#settings` exposes the same frozen
  reads to routes.
  - `MONK_ENV` is now a first-class Settings key, implicitly declared
    and validated at Boot against a fixed four-value set
    (development/test/staging/production) — an invalid value raises
    `InvalidMonkEnvError`. `Monk.env` returns a frozen `Environment`
    value object with `.development?`/`.test?`/`.staging?`/
    `.production?` predicates, replacing ad hoc `ENV["MONK_ENV"] ==
    "production"` checks in assets and request logging.
  - `monk new` scaffolds now ship `config/settings.rb` (loads `dotenv`
    if present, otherwise a no-op) required ahead of the app class body
    and the `--postgres` `bin/` scripts.
  - Verified under real concurrent Ractor workers, including an
    end-to-end proof in `monk-consumer-test` under a multi-worker `kino`
    pool.
- Routes are now indexed at Boot for O(1) static dispatch (#33):
  `freeze!` builds a static verb/path hash for exact-match routes and a
  per-verb array of dynamic routes with segments precomputed, instead of
  `find_route` linearly re-splitting every registered route's path on
  every request. Params hashes are now only allocated once a route is
  confirmed to match. `bin/benchmark_router` (manual) shows ~210x on a
  static route, ~31x on a 404 miss, and ~5x on a dynamic route at a
  300-route table.

## 0.6.0 - 2026-09-05

### Added

- **WebSockets** (`lib/monk/websocket.rb`, opt-in via
  `require "monk/websocket"`): a hand-rolled RFC 6455 implementation —
  handshake and frame codec (all three length encodings; `ProtocolError`
  on truncated/malformed frames), a connection-per-Ractor server
  (`Monk::WebSocket::Server.new(port:, bind:)`) that moves each accepted
  socket into its own Ractor via `Ractor#send(..., move: true)` so one
  slow or crashing connection never blocks the accept loop or any other
  connection, and a full close handshake (server- and client-initiated,
  plus abrupt-disconnect handling) reported to app code as a plain `nil`
  read.
  - `Registry`: an in-process broadcast Ractor (`register`/`unregister`/
    `broadcast`) that connections subscribe to by key; broadcasts relay
    onto each subscriber's socket from a background thread inside that
    connection's own Ractor, with unconditional unsubscribe in `ensure`
    so no lifecycle path leaks a stale entry.
  - `Server.new(authenticate: true)` extracts identity via
    `Monk::Auth` — `Authorization: Bearer` or the `session_token`
    cookie — with `allowed_origins:` origin checking for
    cookie-derived credentials; ping/pong is answered automatically
    without reaching app code.
  - Verified under real concurrent Ractor workers (ordinary, slow, and
    crashing connections running simultaneously; broadcast from a
    fourth, independent Ractor to multiple real subscribers).

### Fixed

- `Monk.freeze!` is now callable independent of `Base#freeze!`: a
  WebSocket-only app never touches `Monk::Base`, so nothing was freezing
  `Monk::Auth`'s config and the first `Monk::Auth.verify` call from a
  connection Ractor raised `Ractor::IsolationError`. `Server.new
  (authenticate: true)` now freezes on first use, mirroring `Base.call`.

## 0.5.0 - 2026-09-05

### Added

- **Views** (`lib/monk/views.rb`): ERB templates under `views/` (or a path
  set via `views`), compiled once at Boot into instance methods on a
  module `Context` includes — never at request time, since a worker
  Ractor can hold no template cache and must not install methods on a
  shared module. A broken template fails Boot naming file and line.
  `<%= %>` HTML-escapes by default (a deliberate break from stock ERB);
  `raw(x)` opts out, `h(x)` escapes explicitly without double-escaping.
  Layouts are Ruby's own `yield`, applied to the outermost `render` of a
  request only. Data reaches a template as ivars set in the route and as
  a `locals` hash passed to `render`.
- **Static assets** (`lib/monk/assets.rb`): `public/` is walked at Boot
  into a frozen manifest (body, content-type, ETag) served before routes
  for `GET`/`HEAD`. Production serves an exact-match fetch from that
  manifest (path traversal is structurally impossible, not defended
  against); development re-reads from disk per request instead, with a
  containment check. ETag/304 support, `must-revalidate` by default, and
  a `?v=` digest stamp from `asset_path` that earns a year of immutable
  caching.
- **Auth** (`lib/monk/auth.rb` and friends, #28): passwordless login —
  token issuance and single-use atomic redemption, session verification
  and revocation, rate limiting, and cookie/redirect support — wired
  through Boot and real Ractor workers.
- `monk new` now scaffolds a working HTML page (layout, index template,
  stylesheet, ES-module entry point) instead of a bare JSON route.

### Fixed

- `Monk::Assets::TEXT_TYPES`/`BINARY_TYPES` were `{ ... }.freeze`, which
  freezes the hash but not the strings inside it, so the constants were
  never actually `Ractor.shareable?`. In development, every static-asset
  request calls `content_type` from the serving worker Ractor, which
  raised `Ractor::IsolationError` on the very first request. Fixed by
  building both hashes with `Ractor.make_shareable` instead.

## 0.4.0 - Phase 4

- `monk new` / `Monk::Scaffold`: scaffolds a new project's skeleton
  (`Gemfile`, `config.ru`, `.ruby-version`, `views/`, `public/`, and
  `--postgres` for persistence/migrations wiring) from static templates.

## 0.3.0 - Phase 5

- `Monk::Persistence::Pg::Migrator`: plain-SQL migrations
  (`<version>_<name>.up.sql` / `.down.sql`), tracked in a
  `schema_migrations` table, run explicitly (never hooked into Boot).

## 0.2.0

- `Monk::Persistence::Pg` and `Monk::Persistence::Pg::Model`: opt-in raw
  Postgres access and CRUD sugar over plain Symbol-keyed hashes, frozen
  and made Ractor-shareable at Boot alongside routes and error handlers.

## 0.1.0 (#18)

- Packaged Monk as a local gem: routing (`get`/`post`/`put`/`patch`/`delete`
  with path params and a trailing splat), `Context`, `error` handlers,
  `Monk.boot`/`.freeze!` sealing the app into a `Ractor.shareable?`
  structure, and `Monk::StateRactor` for state that must be shared and
  mutated safely across Ractor workers.
