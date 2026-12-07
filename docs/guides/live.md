# Live updates — `Monk::Live`

Server-owned state changes, and every open browser tab showing it updates by
itself: the server renders an HTML fragment with the same views it already
has, pushes it over the WebSocket, and a small client morphs it into the page.
No polling, no client-side copy of the data to keep in sync, no JavaScript of
your own. The decisions behind it are ADRs 0007–0011; this page is how to
use it.

```
monk add live
```

adds it on top of `websocket` (and its transport, Postgres or Redis: see
"Without Redis" below), with a demo in development, a counter whose tabs
update together at `/demo/live` (`--no-demo` leaves it out). Everything
below is what that demo is made of.

## The shape

Two processes, because `Monk::WebSocket` runs as its own process (Kino can't
carry sockets):

```
 HTTP app (bin/server)                      WebSocket process (bin/websocket_server)
 route changes state                        browsers' sockets end here
 Monk::Live.patch(...)  -- transport -->    Monk::Live::HANDLER relays it, per connection
 renders the partial once                   checks each subscription against your rules
```

What carries an update between the two is websocket's transport, chosen once
in `config/websocket.rb` (`monk add websocket --transport=redis|postgres`):
Redis (`Monk::WebSocket::RedisFanout`), or, **if your app already runs
Postgres and doesn't need Redis**, `Monk::WebSocket::PgFanout`, the same
interface with no second piece of infrastructure to run. Live uses that
registry, `AppWebSocket::REGISTRY`, and has no transport of its own. See
"Without Redis" below.

## Publishing (server side)

```ruby
# config/websocket.rb: the registry, over the transport
AppWebSocket::REGISTRY = Monk::WebSocket::RedisFanout.new(Monk::WebSocket::Registry.new, redis_url: Monk::Settings[:redis_url])

# config/live.rb, required by both processes
Monk::Live.configure(registry: AppWebSocket::REGISTRY)

# bin/websocket_server, once at boot, before server.run
AppWebSocket::REGISTRY.listen!

# in a route
Monk::Live.patch "contacts:7", to: "#contact-42", partial: "contacts/_row", contact: contact
```

Both processes build the fanout from the same `config/websocket.rb`, but
only the WebSocket process calls `listen!` on it. That opens the fanout's
subscriber connection (a Redis subscription, or a Postgres `LISTEN`), which
relays updates published anywhere to this process's sockets. It returns once
the subscription is in effect, and raises `Monk::WebSocket::ListenError`
right there if Redis or Postgres can't be reached. Every other process
(`bin/server`, `bin/jobs`, `bin/console`) only publishes, and holds no
subscriber connection. A WebSocket process that forgets `listen!` gets
`Monk::WebSocket::NotListeningError` at the first subscription, rather than
sockets that silently never receive anything from other processes.

`patch` renders `app/views/contacts/_row.erb` **once** and pushes the result to
everyone subscribed to the topic `"contacts:7"`. `to:` is a CSS selector
matched with `querySelectorAll`, so one call can update every element that
matches. The same call takes `mode:`:

| Call | Effect on each matched element |
| --- | --- |
| `patch(topic, to:, partial:, **locals)` | morph it into the new HTML (default; keeps focus, typed text, scroll) |
| `patch(..., mode: :replace)` | swap it outright |
| `append` / `prepend` | insert the HTML as its last / first child; a top-level element whose `id` is already a child is morphed in place instead, so give appended items an `id` |
| `remove(topic, to:)` | delete it (renders nothing) |
| `batch(topic) { \|b\| b.patch(...); b.remove(...) }` | several of the above in one message |

`to:`, `partial:` and `mode:` are reserved keywords; every other keyword is a
local for the partial. A partial reads them as `locals[:contact]`, like any
Monk view.

**A live partial must be request-independent.** It is rendered with a detached
context, not a request: no `params`, no session, no per-request helpers.
Everything it shows must arrive as a local. The default layout is never
applied, and passing a `layout:` local raises.

## Page side

```erb
<ul id="contacts" <%= live_topic "contacts:#{current_user.id}" %>>
  <%= render "contacts/_row", ... %>
</ul>
```

`live_topic` renders `data-live-topic="..."` (several topics allowed,
space-separated) and refuses a topic the server would refuse. The layout loads
the client with `<%= monk_head %>` in its `<head>`, which, once
`config/live.rb` has configured Live, renders:

```html
<meta name="monk-live-url" content="ws://localhost:9293">
<script type="module" src="/_monk/live/monk_live.js"></script>
```

The runtime lives in the gem (`Monk::Live.client_dir`), and Monk serves it at
`/_monk/live/` like any other static file, stamped and cached the same way,
so an app never copies it and never serves an older copy than its gem. An app with `assets false` serves no static files
at all, this client included: serve `Monk::Live.client_dir` at `/_monk/live/`
yourself. A page with no `data-live-topic` never opens a socket (it still
answers `monk-live:refetch`).

What the client does for you:

- Subscribes to every topic on the page and applies patches as they arrive.
- **Keeps what the user is doing.** A morph leaves the focused input's text
  and selection alone, doesn't close a `<details>` the user opened, and skips
  anything inside `data-live-ignore`.
- **Recovers.** It counts messages per connection, and on a gap, a reconnect,
  or a failed refetch it re-fetches the current page and morphs it in, so the
  page converges without a reload. It does the same once on every page load,
  after the server acknowledges its subscriptions: a change published
  between the server's render and the subscribe would otherwise be lost
  (ADR 0021). That's one more request per load of a live page. The same
  holds for topics a refetched page brings: once the server acknowledges
  them, the page is refetched once more. If a refetch comes back as an error, a
  non-HTML response or any redirect (a login page, say) it stops rather than
  morph something wrong. Reconnects back off from 500ms to 30s.
- **Notices a dead socket.** While the page is visible it pings the server
  every 25 s; a socket that answers nothing within 10 s is given up on at
  once (a phone's network can vanish without the browser closing anything)
  and the page reconnects and resyncs. Hidden, closed or frozen
  (`visibilitychange`, `pagehide`, `freeze`), it stops pinging and says
  so once (`{"op":"hidden"}`), which is how [presence](presence.md) knows
  a person is away.
- **Comes back at once, and not before it can.** Shown again, back online,
  resumed after being frozen, or restored from the back/forward cache, it
  probes or reopens its socket without waiting out the backoff. Offline it
  doesn't try. A hidden page whose socket dropped tries once, then waits to
  be shown: iOS resets a socket opened by a hidden page within seconds.

Everything it does is reported as DOM events on `document`, and the one
thing an app can ask of it is an event too; there is no JS API to import or
call. It reports `monk-live:connected`, `disconnected` (`{reason}`: `"closed"` with the
close `code`, `"timeout"`, or `"restored"`), `stale` (a ping went
unanswered), `subscribed` (`{topics, denied}`), `patched`
(`{target, mode, matched}`), `gap`, `resynced` (`{reason}`: `"first"` on
every page load, `"reconnect"`, `"gap"`, or `"app"`), `resync-failed`,
`stopped` (`{reason}`).

The event going the other way: the app dispatches `monk-live:refetch` on
`document` after changing the URL, and the client refetches the page that
URL names and morphs it in, as a resync (`resynced` with `"app"`). It
works on any page that loads the client, with live topics or without.

A resync morphs the whole page back to the server's markup, so whatever
your JavaScript changes in the page when it loads (local times, a scroll
to the newest message) also runs on `monk-live:resynced`. Since every load
resyncs once, that's right after the load too; check the `reason` if the
first one needs to be handled apart.

### Search as you type

A list with a search field or a filter updates as the person types, with
no page load: the URL holds the query, the server renders the list for
it, and Live refetches. Start from a plain GET form, which works without
JavaScript (Enter searches with a page load):

```erb
<form method="get" action="/contacts" id="contact-search">
  <input type="search" id="contact-q" name="q" value="<%= params["q"] %>">
</form>
<ul id="contacts"><%# the rows for params["q"] %></ul>
```

and in the app's JavaScript:

```js
const form = document.querySelector("#contact-search");
let timer;
const refetch = () => {
  const url = new URL(form.action);
  url.search = new URLSearchParams([...new FormData(form)].filter(([, v]) => v !== ""));
  history.replaceState(history.state, "", url);
  document.dispatchEvent(new CustomEvent("monk-live:refetch"));
};
form?.addEventListener("input", (event) => {
  if (event.isComposing) return;
  clearTimeout(timer);
  timer = setTimeout(refetch, 250);
});
form?.addEventListener("submit", (event) => {
  event.preventDefault();
  clearTimeout(timer);
  refetch();
});
```

- **The field keeps what's typed.** A morph never touches the focused
  field's value, so an answer to "ma" doesn't erase the "r" typed while it
  was on its way. It needs a stable `id`, as for any morph.
- **The last query wins.** Refetches asked during a fetch become one more
  fetch, of the URL as it is when that one starts.
- **`replaceState`, not `pushState`**, so each letter isn't a Back step;
  push your own state if each search should be.
- **Answer any query with a page.** A refetch answered with an error or a
  redirect stops Live as a resync does, and the URL now holds that query:
  a reload would show the same error. To recover from a session that
  expired mid-search, reload on `monk-live:stopped`.

### On phones

What the client can't change, measured on real devices: a locked iPhone
resets the page's socket after about 16 s (3 s after switching apps), so
patches sent meanwhile arrive only as the resync on unlock, under a second
after it. Android keeps a locked page's socket for about 5 minutes in
Chrome, delivering patches until the page is frozen, and Chrome reopens it
on unlock. Either way the page is current within a second of being looked
at again; what an app can't count on is a patch reaching a phone in a
pocket. The server side of the same problem, a socket whose peer vanished,
is `ping_interval:` in the [WebSocket guide](websocket.md).

Client-only state inside a patched region is reset by a morph unless the
server's HTML carries it or you mark it `data-live-ignore`. Keep local-only
widgets (an open menu, a half-typed draft outside a focused input) outside
patched regions.

## Who may subscribe

Nothing, until a rule says so:

```ruby
module AppLive
  OWN = proc { |subject, topic| topic == "contacts:#{subject}" }
end
Monk::Live.authorize("contacts:*", &AppLive::OWN)
Monk::Live.authorize("news", anonymous: true, &Monk::Live::ALLOW_ALL)
```

Rule blocks must be Ractor-shareable, so they're built in a module, never at
the top of `config/live.rb`. `Monk::Live::ALLOW_ALL` is a ready-made one for a
topic open to everyone.

- A pattern is an exact topic or a prefix ending in one `*`. **The first
  matching rule decides**, so put specific rules above general ones. A topic
  no rule matches is denied.
- The block gets the verified subject (from `Monk::Auth`, when the WS server
  authenticates) and the topic. A block that raises denies, and the
  reason is logged.
- **Whether visitors get a socket at all** is the WS server's
  `authenticate:` ([`websocket.md`](websocket.md)). With `Monk::Auth`, the
  scaffolded `bin/websocket_server` uses `:optional`: a logged-in user's
  socket carries their subject, and a visitor's comes in anonymous, so
  these rules decide per topic. An app whose live pages are all private
  can use `authenticate: true` instead, which refuses visitors before they
  reach the rules.
- **An anonymous connection is denied unless the rule says `anonymous: true`**,
  and the block isn't called for it. Without this,
  `topic == "contacts:#{subject}"` would let a nil subject subscribe to
  `"contacts:"`.
- **A rule that queries the database** opens a connection in each socket's
  Ractor and keeps it while the page is open. `db_pool:` runs the block in
  a [pool](persistence.md#pools) instead, which the WebSocket process
  starts (`start_pools!`):
  `Monk::Live.authorize("rooms:*", db_pool: :live, &AppLive::MEMBER)`.
  If the pool fails (not started, timed out, full), the rule denies and
  the reason is logged.
- **A rule that queries, on a page with many topics of one kind** (a status
  per person shown, one topic each) costs one query per topic, on every
  page load and reconnect. `batch: true` makes the block decide all of a
  subscribe message's topics that this rule matches first, in one call
  (one pool call with `db_pool:`), and return the allowed ones:

  ```ruby
  module AppLive
    SHOWN = proc do |subject, topics|
      keys = topics.map { |topic| topic.delete_prefix("presence:") }
      Person.shown_keys(subject, keys).map { |key| "presence:#{key}" }
    end
  end
  Monk::Live.authorize("presence:*", db_pool: :live, batch: true, &AppLive::SHOWN)
  ```

  where `Person.shown_keys` is one query, `... WHERE p.key = ANY($2::text[])`
  with the keys as `PG::TextEncoder::Array.new.encode(keys)`, returning the
  keys shown. The block gets at most 100 topics, frozen, and returns an
  Array or a Set of the allowed ones; `nil` or `false` allows none, a
  topic it wasn't asked about is ignored, and anything else (`true`
  included) denies them all and is logged. Anonymous subjects, first
  match wins and a block that raises work as for any rule; a block that
  raises denies its whole batch. `Monk::Live.authorized?(subject, topic)`
  calls it with `[topic]`, for tests. A block that returns a collection
  without `batch: true` denies, and says so in the log: an Array is
  truthy even when empty.
- A client's topic must match `[\w:.\-/@]{1,200}`, and a connection holds at
  most 100 topics (`configure(registry:, max_topics:)`). Denials never say why
  or whether the topic exists.
- Rules run when a client subscribes. **Access is not re-checked while it is
  connected**: someone who loses access keeps receiving that topic until they
  disconnect.

Choosing topics: one per recipient (`contacts:7`, each user subscribes to
their own channel, and you publish once per person to tell) is the default
that fits deny-by-default. One per entity (`contact:42`, everyone watching
that contact subscribes) works too and needs a rule that can answer "may this
subject watch this entity?". A fragment that differs per viewer only works
with recipient topics.

## Running it

- **Both processes must be up, plus the transport** (Postgres or Redis).
  `bin/server` publishes, `bin/websocket_server` (which runs
  `Monk::Live::HANDLER`) delivers.
- The WebSocket server allows sockets from `PUBLIC_URL`
  (`config/settings.rb`, every app has it), plus any other origins listed
  in `WS_ALLOWED_ORIGINS`. `LIVE_WS_URL` is what the layout gives the
  client: `ws://localhost:9293` in development (a direct port, no proxy
  locally), a `wss://`/`/ws` path under `PUBLIC_URL` outside it — the
  shape `docs/guides/deploying.md`'s reverse-proxy setup expects. Set it
  directly for anything that default doesn't fit. Outside development and
  test it must be `wss://`, or boot refuses it
  ([`settings.md`](settings.md#values-refused-at-boot)).
- The HTTP process must have booted (`Monk.boot`) before publishing, because
  views are frozen there; otherwise `Monk::Live::NotFrozenError` says so.
- **If the transport is down,** `Monk::Live.patch` still delivers to
  subscribers in its own process, then: with Redis it raises
  (`Redis::CannotConnectError`), so a route that publishes after a
  successful write fails with it (wrap the call in your own `rescue` if a
  missed push shouldn't fail the request); with Postgres, through the
  scaffold's pool, it logs the failure and returns. Either way the pages
  catch up at their next resync.
- If delivering to a connection fails unexpectedly, the server closes that
  connection (code 1011), and the client reconnects and re-syncs. The
  WebSocket process does the same to every open connection after its
  listener reconnects (below).

## Without Redis: Postgres LISTEN/NOTIFY instead

websocket needs a transport because `bin/server` and `bin/websocket_server`
are always two processes, and *something* has to carry a publish between
them; it's also what reaches every WebSocket process when there are several
([`websocket.md`](websocket.md#several-processes)). When exactly one of Postgres and Redis is installed,
or added in the same command, `monk add` uses it; otherwise you pass
`--transport`, since guessing which one your app has would be as likely to
give it a config that can't connect as one that can.

With `--transport=postgres`, `config/websocket.rb` builds
`Monk::WebSocket::PgFanout`, carrying the publish over `LISTEN`/`NOTIFY`,
so there's no Redis to run at all:

```ruby
# config/websocket.rb
Monk::Persistence::Pg.pool(:notify, size: 1)

module AppWebSocket
  def self.build_registry
    Monk::WebSocket::PgFanout.new(Monk::WebSocket::Registry.new, db_pool: :notify)
  end

  def self.start!
    Monk::Persistence::Pg.start_pools!(:notify)
  end

  REGISTRY = build_registry
end
```

It publishes through a [pool](persistence.md#pools) of size 1 on the
`:primary` database (`DB_*`), so a process holds one publishing connection
however many Ractors publish, with no new configuration and no
`REDIS_URL`. The LISTEN, in `bin/websocket_server` only, has a connection
of its own. The pool has to be started in every process that publishes:
`config/load.rb` calls `AppWebSocket.start!` at the end (`bin/server`,
`bin/jobs`, `bin/console`, the tests), and so does `bin/websocket_server`.

Without the pool, `pg_opts: Monk::Persistence::Pg.connection_options(:primary)`
instead of `db_pool:` gives each Ractor that publishes a connection of its
own (8 for 8 web workers), and there is nothing to start.

Through the pool, `Monk::Live.patch` doesn't wait for Postgres: a publish
that fails is logged instead of raised, and the page catches up at its
next resync. Size 1 because one worker keeps a sender's patches in the
order they were published; a larger pool is refused. The design is in
[`design/live-pg-fanout.md`](../design/live-pg-fanout.md).

Two real tradeoffs, not just a syntax swap:

- **`Monk::WebSocket::PgFanout::MAX_NOTIFY_PAYLOAD_BYTES` (8000, exclusive)
  is a hard Postgres limit on a single `NOTIFY` payload.** `RedisFanout` has
  no such cap. `#broadcast` raises `Monk::WebSocket::PayloadTooLargeError`
  before ever hitting Postgres if a rendered fragment (plus a small amount of
  internal framing) is too big — shrink the fragment, or use `RedisFanout` if
  your partials can be large.
- **Both transports recover from a dropped connection.** When Postgres or
  Redis restarts or fails over:
  - The publisher (in `bin/server`, `bin/jobs`) reconnects. `PgFanout`'s
    checks its connection before each publish, the way
    [`persistence.md`](persistence.md#when-the-connection-drops) describes,
    and never retries a publish that failed, since it may have gone
    through. `RedisFanout`'s relies on redis-rb, which reconnects and sends
    a failed command once more: if the connection drops after Redis has
    already received a publish, that patch arrives twice. While the server
    is down, `Monk::Live.patch` raises, after delivering to subscribers in
    its own process (above).
  - The WebSocket process's listener (`LISTEN`, or Redis's `PSUBSCRIBE`)
    reconnects, retrying after 0.5 s, then twice as long each time, up to
    30 s. Anything published while it was down is lost, and no page can
    tell, so once it listens again it closes every open socket with
    `1011`. Each page reconnects and refetches itself (its jittered
    reconnect spreads the refetches), which brings back whatever it
    missed. Both events are logged.

## Cost and limits

Rendering is cheap (about 3µs a fragment); delivery is what scales, roughly
with subscriber count. Measured on an 8-core Mac: about 100ms to fan one
message out to 1,000 connections on a single topic, during which the
single-threaded registry also holds up every other subscribe and
unsubscribe. Per-recipient topics keep those counts small. Not built, on
purpose: client → server events (`onclick` and forms over the socket),
per-viewer diffing, replay of missed messages (a resync re-fetches the page
instead). Who is online is [presence](presence.md), `monk add presence`.

Rate limiting or throttling of chatty topics (typing indicators, say) is the
app's job.
