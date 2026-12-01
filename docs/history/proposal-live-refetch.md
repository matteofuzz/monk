# Proposal: an app can ask Live to refetch its page (search as you type)

Status: proposal, 2026-12-01, from monk_talk's 0.4.13 (search in Chats:
`monk_talk/doc/v0-4-13_implementation_plan.md`, decision 8). Not planned:
for the Monk session to discuss, decide and give a release.

## Why

A list with a search field or a filter wants to update as the person
types, without a page load: `?q=mar` from the server, the list morphed in
place. Any Monk app with a list has that need (chats, contacts, orders,
an admin table).

The Live client already does exactly that: its resync refetches
`location.href` and morphs `<body>` (`resync()`,
`lib/monk/live/client/monk_live.js`), keeping focus and the value of the
field being typed in (`ignoreActiveValue: true`), `data-live-ignore` and
`<details open>`, and reconciling the topics afterwards. But it's private
to the module: an app can watch it (`monk-live:resynced`), never ask for
it.

So an app today has two bad choices:

- **Its own fetch and swap.** It duplicates the resync (fetch, parse,
  morph, keeping focus, the "not the app page" verdict), without
  Idiomorph unless it bundles its own copy, and its swapped list is
  morphed back at the next resync unless its URL already says the same.
- **Search on Enter only:** a full page load per query.

The right design already exists in ADR 0011: the URL is the page, the
server renders it, the client refetches. What's missing is a way for the
app to say "the URL changed, refetch now".

## The change

### 1. `monk-live:refetch`, an event the app dispatches

```js
history.replaceState(null, "", "/?q=mar");
document.dispatchEvent(new CustomEvent("monk-live:refetch"));
```

The client listens on `document` and runs its resync with the reason
`"request"`, so `monk-live:resynced` arrives with `{ reason: "request" }`
and the app's usual `resynced` handlers run. Everything else is the
resync's as it is:

- **Coalescing:** a refetch during a resync sets `resyncAgain`, so the
  next fetch reads `location.href` as it is *then*: typing "m", "ma",
  "mar" quickly ends with the page of "mar", never with an older one
  last.
- **The field being typed in** keeps its value and focus
  (`ignoreActiveValue`), so a slow answer never overwrites letters typed
  after it was asked. Its element needs a stable `id`, as for any morph.
- **A verdict** (an error, a redirect to sign-in) stops Live as a
  resync does.
- **A failure** (offline) retries with the resync's backoff.

**On every page that loads the client, topics or not.** `start()`
returns early on a page with no `data-live-topic`; the listener is
registered before that, so a plain list page (no socket) can refetch
too. Without a socket, the refetch is the same fetch and morph, minus
`reconcileTopics()`.

The precedent is `monk-offline:check`, an event the app dispatches for
Monk's `offline.js`: an event, not a global object, so no app depends on
load order or a `window.MonkLive`.

### 2. `data-live-refetch` on a GET form (to decide)

The common case, declaratively, so the app writes no JavaScript:

```erb
<form method="get" action="/" data-live-refetch>
  <input type="search" id="chat-search" name="q" value="<%= @query %>">
  <input type="hidden" name="unread" value="<%= params[:unread] %>">
</form>
```

- On `input`, after `data-live-refetch-delay` ms of quiet (default 250),
  the client builds the form's GET URL from its fields (empty ones
  left out), `history.replaceState`s it and refetches.
- On `submit`, the same at once, and the form isn't sent.
- Without JavaScript, or before the client loads, it's a plain GET
  form: Enter searches with a page load. Nothing breaks.
- `replaceState`, not `pushState`: each letter isn't a Back step. An app
  that wants one per search pushes its own state and dispatches the
  event.

It's a convenience over part 1, about 30 lines. Monk could ship part 1
alone and add part 2 once a second app asks; monk_talk would then call
the event from its own `app.js` (a debounce and `replaceState`, ~15
lines).

## Considered, not chosen

- **A global `window.MonkLive.refetch()`.** Works, but makes the client
  a global API with a load order; the event needs neither and matches
  `monk-offline:check`.
- **Refetch only a region** (`data-live-region="#chats"`, fetch and morph
  that element). Less to morph, but the server still renders the whole
  page, and two ways to update a page (region and body) double what an
  app must keep right. The whole-body morph is already cheap: it's what
  every page load does once since 0.29.
- **A server-side "search" endpoint returning a partial.** That's the
  per-feature API ADR 0011 avoids: the page is the one definition of
  what it shows.

## Tests

- `test/live_client_js_test.rb`: the event triggers one fetch of
  `location.href` and a morph; three events during a fetch end in one
  more fetch, of the latest URL; `resynced` carries `"request"`; a page
  with no topics refetches without opening a socket.
- `test/live_client_browser_test.rb` (Chrome): typing in a
  `data-live-refetch` form updates a list from the server, the field
  keeps its value and focus while answers arrive, and the URL holds the
  query (a reload shows the same list). Without part 2: the same through
  the event.
- The guide's API list (`docs/guides/live.md`): `monk-live:refetch`, the
  `"request"` reason, and a "Search as you type" recipe.

## Open

1. Part 1 alone, or 1 and 2 together.
2. The release (0.32?), and whether it waits for anything else.
3. The reason's name: `"request"`, or `"app"`.
