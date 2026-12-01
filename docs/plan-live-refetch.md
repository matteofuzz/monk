# Plan: an app can ask Live to refetch its page (0.32.0)

Status: planned 2026-12-01, from [`history/proposal-live-refetch.md`](history/proposal-live-refetch.md)
(monk_talk 0.4.13 waits for it). Built 2026-12-01 on `main_dev/v_0_32`;
left: the check in monk_talk, in "Done when".

## Review of the proposal

Feasible, and small: the resync already does everything a search as you
type needs (fetch `location.href`, verdict, morph with `ignoreActiveValue`,
coalescing through `resyncAgain`, retry with backoff). What's missing is a
way in. It fits ADR 0011 (the URL is the page) and the
`monk-offline:check` precedent (an event, no global API).

Five things the proposal gets wrong or leaves out:

1. **The first-connect guarantee breaks (ADR 0021).** `onopen` sets
   `needsResync = true` and the `subscribed` ack resyncs. A refetch that
   *finishes* between `onopen` and the ack sets `needsResync = false`, so
   the ack doesn't resync, and a patch published between that fetch and
   the subscribe is lost. Typing while the page loads makes it likely.
   (`comeBack()` can already do it today, rarely: it resyncs when
   `isOpen()`, before the ack.) Fix: a resync clears `needsResync` only
   if no subscribe was waiting for its ack when its fetch *started*, and
   none was sent while it ran (found by the test: a refetch started
   before the socket opened cleared the `onopen`'s resync).
2. **New topics from a refetch can miss a patch.** `reconcileTopics()`
   subscribes to topics the morphed page brings, after the fetch: a
   publish between the two is lost. Pre-existing for gap/reconnect
   resyncs, but a search that shows other rows (a topic per chat) makes
   it routine. Fix: when it adds topics, set `needsResync`, so their ack
   resyncs once more (the same rule as 1; one extra fetch only when
   topics were added, never a loop: the next reconcile adds nothing).
3. **The listener must not sit behind `start()`'s returns.** `start()`
   returns on a page with no `monk-live-url` meta as well as on one with
   no topics. Register `monk-live:refetch` at module level, before
   `start()` runs; a refetch with no socket skips `reconcileTopics()`
   (it already returns when the socket isn't open).
4. **A verdict on a refetched URL stops Live for the whole page.** A
   query that makes the server 500 (or redirects to sign-in) stops the
   socket, and the URL now holds that query, so every later resync would
   stop too. That's consistent with ADR 0011 (that URL *is* an error
   page; a reload shows the same), so keep it, but say so in the guide:
   the search route must answer any `q` with a page, and an app that
   wants to recover listens for `monk-live:stopped` and reloads.
   A refetch after `stopped` still runs (resync has no guard on entry,
   only its retries do); keep that: it's harmless and lets the page
   follow the URL.
5. **The JS tests in the proposal can't be written there.**
   `test/live_client_js_test.rb` only runs `protocol.js`'s pure logic
   under Node; `monk_live.js` (fetch, DOM, Idiomorph) is tested only in
   Chrome (`test/live_client_browser_test.rb`). The event's tests go in
   the browser test, which already has the coalescing, verdict and retry
   cases to copy from.

## Decisions (the proposal's "Open")

1. **Part 1 only.** The event is the missing primitive; the form is a
   convenience over it (debounce, `FormData` to URL, `isComposing`, an
   `action` on another path, submit). Lightness over features: the
   guide gets the ~15-line recipe instead, and `data-live-refetch` waits
   for a second app that writes the same recipe.
2. **0.32.0, on its own.** It blocks monk_talk 0.4.13 and needs nothing
   else; Ruby 4.1 (roadmap 11) is after 2026-12-25 and separate.
3. **Reason `"app"`.** `"request"` reads as an HTTP request (every resync
   is one); the other reasons name the trigger, and here the trigger is
   the app asking.

## The change

`lib/monk/live/client/monk_live.js`, about 15 lines:

- **The event.** At module level:
  `document.addEventListener("monk-live:refetch", () => resync("app"))`.
  Works on any page that loads the client, topics, meta or not.
- **Acks.** `pendingReplies`: `+1` on each subscribe or unsubscribe sent
  (`send()`, from `onopen` and `reconcileTopics()`), `-1` on its reply
  (`subscribed`, `unsubscribed`, `error`), `0` on `onopen`; `sentCount`
  counts every one ever sent. `resync()` clears `needsResync` only if
  `pendingReplies` was 0 at its start and `sentCount` didn't move while
  it ran (review 1). The `subscribed`/`unsubscribed` handlers resync when
  `needsResync` is set and no reply is pending.
- **`needsResync` holds the pending resync's reason** (`"first"`,
  `"reconnect"`, a failed one's) instead of `true`, so an app refetch
  before the ack doesn't take the `"first"` resync's reason.
- **New topics resync.** `reconcileTopics()` returns whether it
  subscribed to any; then `needsResync ??= why` (review 2), and their ack
  resyncs, reporting the same reason as the resync that brought them.
- **Header comment**: "No JS API" becomes "No JS API: it takes one
  event, `monk-live:refetch`, and reports through `monk-live:*` events".

Nothing on the server side.

## Tests

`test/live_client_refetch_browser_test.rb` (Chrome), with a page whose
list follows `?q=` (`PageServer#serve_by_path`); the two review tests use
a rule that answers a `t:slow` subscribe 1.5 s late, and fail on the old
client with only the listener added:

- `replaceState` + the event refetches once and morphs the list;
  `resynced` carries `{ reason: "app" }`.
- Three events during a slow fetch end in exactly one more fetch, of the
  latest URL (the list shows the last query).
- The focused search field keeps its value and caret while an older
  answer arrives (type after dispatching, slow the response).
- A page with no `data-live-topic` refetches and still opens no socket.
- A refetch answered with a redirect stops (`stopped`), page untouched.
- **Review 1:** a refetch completing between `onopen` and the ack (hold
  the ack, or publish right after the refetch) doesn't lose a patch
  published before the subscribe.
- **Review 2:** a refetch that brings a new topic, with a publish to it
  between the fetch and its subscribe, ends with the published change in
  the page.

Suite with 0 skips (Postgres, Redis, floci up), and the Node tests.

## Docs

- `docs/guides/live.md`: the API paragraph gains `monk-live:refetch` (the
  one event an app dispatches) and the `"app"` reason. A "Search as you
  type" recipe: a GET form that works without JS, `app.js` debouncing
  `input` (skipping `isComposing`), building the URL from `FormData`
  (empty fields left out), `replaceState`, dispatching; the field needs a
  stable `id`; the route answers any query with a page; `stopped` to
  reload if wanted.
- `CHANGELOG.md` 0.32.0: Added (the event, the reason); Fixed (review 1
  and 2: a patch could be lost around a resync before the ack, or to a
  topic a resync brought).
- `docs/guides/upgrading.md` 0.32: nothing to change (the client is
  served from the gem; apps that vendor `monk_live.js` copy it again).
- `docs/roadmap.md`: a 0.32 entry. `CONTEXT.md` if it lists Live's events.
- `lib/monk/version.rb` → `0.32.0`; `docs/framework-comparison.md` if
  Live's row mentions client API.
- The proposal moves to `docs/history/`.

## Done when

- The tests above pass in Chrome, full suite 0 skips.
- In monk_talk (by its session, not this one): search in Chats as you
  type, on desktop and a phone, with a message arriving mid-search.
