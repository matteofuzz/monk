# Monk

A minimalistic, Sinatra-style Ruby web framework designed to be fully `Ractor`-safe: every app it produces is a valid Rack 3 app that is also `Ractor.shareable?`, so it can be served in parallel across Ractor worker pools (e.g. by the Kino server) without silently losing that safety property. Named after Thelonious Monk.

## Language

**StateRactor**:
A user-instantiated, general-purpose primitive (`Monk::StateRactor.new(initial_value)`) that wraps a piece of mutable state inside its own dedicated Ractor. Route code reads it via `#value` and mutates it atomically via `#update { |current| new_value }`, both synchronous calls implemented as request/reply messaging (`Ractor::Port`) under the hood, serialized for free since the owning Ractor processes one message at a time. It is Monk's only sanctioned way to hold cross-request mutable state, because a `Ractor` instance itself is always `Ractor.shareable?` regardless of the mutable state it encapsulates internally — a `StateRactor` instance is frozen at construction and is therefore always shareable too. An `#update` block must be built where `self` is shareable (a Class, as at app-definition time) rather than written inline inside a route handler (where `self` is `Context`, deliberately not shareable) — `Ractor.make_shareable` always requires a Proc's lexical `self` to be shareable, regardless of what the block body touches, so the block should be predefined once and referenced from route handlers rather than written at the call site.
_Avoid_: Shared state, actor, state actor, global state

**Context**:
The per-request object created fresh inside a worker Ractor for each incoming request, exposing helpers like `params`, `halt`, and `json`. At `Boot` each route block becomes a private method of `Context`, so inside the block `self` is the request's Context (`get("/x") { params }`); a block that takes a parameter also gets the Context as that argument (`get("/x") { |ctx| ctx.params }`). A Context is never shared across Ractors and is therefore exempt from the app's shareability constraints.
_Avoid_: Request object, env, scope

**Boot**:
The lifecycle step, triggered by calling `.freeze!`, that seals an app's route table, Context class, and helpers into a `Ractor.shareable?` structure. It is the one explicit primitive for this transition — callable directly (e.g. in a test asserting the app boots successfully) or triggered by `Monk.boot(App)` in `config.ru`, so ordinary usage never calls it by hand. It works uniformly whether the app is served in classic style (`run App`, routes live on the class) or modular style (`run App.new`, routes live on an instance).
_Avoid_: Freeze, initialize, setup

**View**:
A `.erb` template compiled at `Boot`, in the main Ractor, into an ordinary instance method on a shareable module that `Context` includes — so rendering is a plain method call inside the worker that serves the request, `self` inside a template is that request's `Context` (bare `params`, `render`, and ivars set by the route all resolve), and a template's syntax error fails the boot naming file and line rather than surfacing on a live request. Never compiled at request time: a worker Ractor can hold no template cache and must not install methods on a shared module, which rules out the lazy-compile-and-cache design every other Ruby template engine uses. `<%= %>` HTML-escapes by default (a deliberate break from stock ERB); `raw(...)` opts out. Data reaches a View two ways, both without machinery: ivars set in the route, and the `locals` hash passed to `render`.
_Avoid_: Template object, partial, view object, ERB file

**Layout**:
A View rendered around another View's output, receiving it through Ruby's own `yield` — a consequence of Views being real methods rather than a feature built for the purpose. Applied to the outermost `render` of a request only, so a partial rendered from inside a template isn't wrapped again.
_Avoid_: Wrapper, master page, shell

**Asset manifest**:
The frozen map from URL path to body, content-type and ETag, built by walking the assets root once at `Boot` and sealed with the route table. Every static response outside development is served from it, which makes path traversal structurally impossible rather than defended against — a path that wasn't enumerated at boot simply isn't a key. Development bypasses it and reads the file per request instead, so an edited stylesheet needs a refresh rather than a restart.
_Avoid_: Asset pipeline, static middleware, cache

**Settings**:
A boot-frozen facility for app-defined configuration values. An app declares its keys once via `Monk::Settings.configure { required :key; optional :key, default: ... }`; required keys missing at `Boot` raise, and so do some values that are present but wrong (`PUBLIC_URL`, `LIVE_WS_URL`, `AUTH_SECRET`; `docs/guides/settings.md`), the same fail-fast posture `Boot` already takes elsewhere. Values are read back either as `Monk::Settings[:key]` or, per-request, as `Context#settings` — and reading a key nobody declared raises rather than returning `nil`. Keys are flat (no namespacing) and values are always Strings — no type coercion. Deliberately separate from `Persistence.register` and `Auth.configure`, which keep their own bespoke per-feature config; `Settings` is for `MONK_ENV` and everything else an app needs to configure.
_Avoid_: Config, configuration, options

**MONK_ENV**:
The tier an app is running under: one of four values — `development` (the default when unset), `test`, `staging`, `production` — read via `Monk.env` and its predicates (`.development?`, `.test?`, `.staging?`, `.production?`). Internally it's just the `:monk_env` key inside `Settings`, given its own reader because it's checked on nearly every request. `development` is the only tier with verbose request logging and disk-read (rather than manifest) asset serving; `test`, `staging`, and `production` all behave alike for those two checks.
_Avoid_: RACK_ENV, environment, mode

**LOG_LEVEL**:
The minimum severity `Monk::Log`'s `.debug`/`.info`/`.warn`/`.error` methods actually write, one of four values — `debug`, `info` (the default when unset), `warn`, `error`, least to most severe. Internally it's just the `:log_level` key inside `Settings`, resolved once at `Boot` into `Monk::Log`'s own threshold rather than read per call. A call below the threshold is a no-op, not buffered or dropped after formatting — cheap enough to leave debug logging in place across environments rather than stripping it. Distinct from `#write`, `Monk::Log`'s unconditional per-request access-log line, which `LOG_LEVEL` never gates.
_Avoid_: verbosity, log verbosity, debug mode

**Live**:
`Monk::Live`: an opt-in layer (`require "monk/live"`) above `Monk::WebSocket` that pushes server-rendered HTML to open browser tabs. Server-owned state stays on the server: a route changes it and calls `Monk::Live.patch`, and a small client morphs the resulting fragment into the page, so there is no client-side copy to keep in sync. Lives beside `Monk::WebSocket` and `Monk::Auth` in `lib/monk/`, and neither of those depends on it.
_Avoid_: LiveView, reactive framework, realtime layer

**Topic**:
An opaque name (`"contacts:7"`) that publishers address and pages subscribe to; it maps onto a `Registry` key. Both per-recipient topics (`contacts:7`) and per-entity ones (`contact:42`) work on the same primitive. Subscribing is denied by default: only a topic matched by a `Monk::Live.authorize` rule is allowed, and an anonymous connection is denied unless the rule says `anonymous: true`.
_Avoid_: Channel, room, stream

**Patch**:
One DOM operation pushed to a page: a CSS selector, a mode (`morph`, `replace`, `append`, `prepend`, `remove`) and HTML. A publish is a patch, or a batch of them, rendered once by the publisher and shared by reference (as a frozen String) with every subscriber.
_Avoid_: Update, diff, delta

**Live partial**:
A `Monk::Views` template rendered for a patch. It runs with a detached `Context`, not a request, so it sees only its `locals` (`locals[:contact]`), never `params`, the session or per-request helpers, and it is never wrapped in the default layout.
_Avoid_: Component, widget

**Resync**:
How the client recovers when it may have missed a patch (a `seq` gap, a reconnect, a failed refetch): it refetches the current page over HTTP and morphs it in, keeping focus and typed text. The page's own view is the only definition of what a region looks like, so patches are an optimization over "the page can always be re-fetched". If the refetch isn't the app page (an error, a non-HTML answer, any redirect) the client stops instead of morphing.
_Avoid_: Snapshot, refresh, replay

**Job**:
A unit of background work: a `Monk::Job` subclass with a `self.perform`, and one enqueued call of it (`SendReceipt.enqueue(42)`), stored as a row in `monk_jobs` plus its payload. Its arguments are plain JSON values, checked when it's enqueued. A job may run more than once (delivery is at-least-once), so it has to be safe to repeat. The class is found again in the job process by its name, only ever among loaded `Monk::Job` subclasses.
_Avoid_: Task, worker (a worker is what runs jobs), message

**Queue**:
A name a job is enqueued under (`queue "mailers"`, `"default"` otherwise), and nothing more: there's no queue object or table of its own, only a column. A job process serves the queues it's given, in order.
_Avoid_: Channel, topic (a Live term), tube

**Job state**:
Where a job is in its life, one of four: `available` (can be claimed now), `scheduled` (not due yet: enqueued with `wait:`/`at:`, or waiting to retry), `running` (claimed by a job process), `failed` (out of attempts, or never worth retrying; kept until retried or discarded). A finished job has no state: it's deleted. Each state has its own partial index, so claiming never looks at scheduled or failed jobs.
_Avoid_: Status, stage

**Payload**:
The part of a job the queue itself never updates: its class name, its JSON arguments, and its last error, in `monk_job_payloads`. Kept apart from the narrow `monk_jobs` row that claiming rewrites, so a claim never rewrites the arguments (ADR 0013).
_Avoid_: Body, data, message

**Job process**:
`bin/jobs`: one OS process running `Monk::Jobs::Runtime`, a supervisor in its main Ractor and a pool of worker Ractors, each running one job at a time on its own database connection. It checks in (`monk_processes`) so that, if it dies, another job process gives its running jobs back to the queue. Never embedded in the web server's process.
_Avoid_: Worker (one worker Ractor inside it), daemon, consumer

**Stager**:
The job process supervisor's once-a-tick step that turns due `scheduled` jobs into `available` ones, in batches. Every job process runs it; `SKIP LOCKED` keeps two from moving the same job. It's why a scheduled job or a retry can start up to one tick late.
_Avoid_: Scheduler (that's recurring jobs), dispatcher, promoter

**Recurring task**:
One declared schedule: `Monk::Jobs.recurring "purge_sessions", PurgeSessions, cron: "0 3 * * *"`, in `config/recurring.rb`. It has a key (its identity in the database, kept when the job class is renamed), a job class, a cron expression in UTC, and the args to enqueue with. One job class can have several, with different args.
_Avoid_: Cron job, schedule (the cron expression is its schedule), periodic job

**Occurrence**:
A minute a recurring task's cron expression matches, in UTC: the moment a run of it is due.
_Avoid_: Tick (the supervisor's), run (a run is the job enqueued for an occurrence)

**Checkpoint**:
The latest occurrence a recurring task has been handled for (enqueued, skipped while pending, or set when the task was first seen or its cron expression changed). One row per task in `monk_recurring_tasks`; it only moves forward, which is what stops two job processes from enqueueing the same occurrence (ADR 0016).
_Avoid_: Last run (nothing may have run), cursor

**Scheduler**:
The job process supervisor's once-a-tick step that handles each recurring task's most recent occurrence. Every job process runs it; the checkpoint makes sure one of them enqueues each occurrence. Separate from the stager, which it sits next to.
_Avoid_: Cron, dispatcher, stager (that moves due scheduled jobs)

**Monk module**:
A part of Monk an app adds with `monk add`: `postgres`, `redis`, `mail`, `llm`, `auth`, `mcp`, `jobs`, `websocket`, `live`, `presence`, `storage`, `pwa`, `push`, `deploy`. In an app it is a config file, `config/<module>.rb` (`config/persistence.rb` for postgres; `compose.yaml` for deploy), which `config/load.rb` requires when it exists, plus the files and lines its Generator wrote. Not a Ruby `Module`: when the two could be confused, say "Monk module".
_Avoid_: Feature, plugin, flag (`monk new` had flags before ADR 0017)

**Generator**:
The code behind `monk add <module>`: one per Monk module, declared with `Monk::Generator.define`. It only creates files and appends lines to the end of a few shared ones, so the result doesn't depend on which other modules an app has or the order they came in. Its files have roles: wiring (the module runs without it), example, test, view or demo.
_Avoid_: Scaffold (the whole of what `monk new` and `monk add` write), template (a file a generator copies)

**Example**:
A block of commented code a Generator writes where that code would go, between `# monk:example <tag>` and `# monk:end`: what an app writes to use a module (routes, a rule, a mailer). Lines `# # ...` are notes; the rest is code to uncomment. Monk's tests uncomment every Example and run it. A demo is different: working code, development only (live's `/demo/live`).
_Avoid_: Sample, snippet, demo

**Transport**:
What carries a broadcast between `bin/server`, `bin/jobs` and `bin/websocket_server`, which are always separate processes: Postgres `LISTEN`/`NOTIFY` (`PgFanout`) or Redis (`RedisFanout`), chosen once per app in `config/websocket.rb`. Live has none of its own: it uses websocket's.
_Avoid_: Fanout (the object that uses a transport), backend, adapter

**LLM account** (account):
One provider account of `Monk::Llm`, from a URL whose scheme names the wire format it speaks (`anthropic://`, `openai://` for any OpenAI-compatible API, `fake://` in development and test), with its key, host and default model. An app names its accounts (`default`, `fast`) and each call picks one.
_Avoid_: Provider (one company can speak both formats), client, connection

**Tool** (MCP tool):
One thing a person's agent can do in the app through `Monk::Mcp`: a name, a description the agent reads, the JSON Schema of its input, and a block run with `(args, ctx)`, where `ctx.subject` is the person the agent acts for. A constant in `app/tools/`, listed in the app's MCP server.
_Avoid_: Action, command, function (the model's word for the same thing at the API level)

**Storage**:
`Monk::Storage`: an opt-in module (`require "monk/storage"`) that stores the files users send as bytes under a key, in an S3-compatible bucket or, in development and test, on the local disk (the file backend). One `STORAGE_URL` picks the backend. It keeps no record of a file: filename, owner and size live in the app's own table.
_Avoid_: Attachments, Active Storage, uploads (one way files arrive), blob

**Key**:
The name of one stored object (`media/1f0c…`): lowercase segments joined by `/`, made by `generate_key` from a prefix and 128 random bits, never from a user's filename or the file's contents. The same key means the same object on every backend.
_Avoid_: Path, filename, blob id

**Upload** (`tmp/` upload):
A file a browser PUT straight to the bucket through a `presigned_put` link, under a key in `tmp/`, before the app has checked it. It becomes the app's file only at confirm; one never confirmed is deleted by the bucket's lifecycle rule after a day.
_Avoid_: Attachment (the app's record of a confirmed file), pending file

**Confirm**:
The app's own route, called by the browser after an upload, and the only signal that one happened: it `head`s the `tmp/` object, checks its first bytes with `Sniff`, `copy`s it to its final key, `delete`s the `tmp/` copy (in that order), and records it. Monk has no helper for it, since S3 has no rename.
_Avoid_: Promote, move, finalize

**Signed link**:
A URL to one object that works without credentials until it expires: `url(key)` for a download (GET), `presigned_put` for an upload (PUT, with the type and length inside the signature). SigV4 on S3; an HMAC token at `/_monk/storage/<token>` with the file backend. Never written into a page: a page links to the app's route, which checks access and redirects to one.
_Avoid_: Presigned URL (fine for S3, but the file backend's isn't one), public URL, temporary URL

**Cache window**:
The period (an hour by default) `url` rounds its signing time down to, so every link for a key within it is the same URL and the browser's cache works. A link is valid until the end of its window plus `expires_in`, at most 7 days in all.
_Avoid_: TTL, expiry (that's `expires_in`)

**Push subscription**:
One browser's permission to be sent notifications: an endpoint at its vendor's push service, and two keys (`p256dh`, `auth`) to encrypt for it. Stored as a row of `push_subscriptions` tied to the auth session it was made in, and counts until that session is revoked, or expired for longer than `Monk::Auth`'s `expired_retention` (ADR 0020, amended in 0.28). The endpoint is a secret: whoever knows it can send to that browser.
_Avoid_: Device token, registration, push token

**VAPID keys**:
The app's P-256 key pair (`VAPID_PUBLIC_KEY`, `VAPID_PRIVATE_KEY`, base64url): browsers subscribe with the public one, and every push carries a token signed with the private one. One pair per environment, from `monk push keys`; changing it ends every subscription.
_Avoid_: Push keys, server keys, application server key (the browser's name for the public one)

**Notification payload**:
What `Monk::Push.notify` sends, at most 3993 bytes once JSON: by the scaffold's convention `{ title, body, url, tag }`, which `sw.js` shows as a notification and opens on a click. Monk doesn't enforce the shape.
_Avoid_: Message (the encrypted request as a whole), push data

**Cross-site request**:
A browser's POST, PUT, PATCH or DELETE sent by a page of another site, which `Sec-Fetch-Site` says (or, without it, an `Origin` that isn't the request's `Host`). Monk refuses it with a 403 on every route unless the route says `allow_cross_origin: true`. A request with neither header (curl, a server's webhook) isn't one: no browser sent it.
_Avoid_: CSRF (the attack; the token `require_csrf!` checks is a second, auth-only defence), cross-origin request (also covers reads, which aren't refused)

**Flash**:
One message for the next page after a redirect, `redirect(path, flash: "Saved.")`, read with `flash`: a short-lived cookie the reading page's response clears. A failed submit doesn't use it; it renders the form again with its own errors.
_Avoid_: Notice, alert, flash hash (there's one message, not kinds)

**Deploy stack**:
What `monk add deploy` writes for one Linux host with Docker: `compose.yaml`, the `Caddyfile`, `.env.production.example` and `bin/deploy_env`. Each Monk module adds its own services and settings to it, before or after deploy is added. `.env.production`, made on the host from the example, holds the secrets and is part of every backup.
_Avoid_: Production config, infrastructure
