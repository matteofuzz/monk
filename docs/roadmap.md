# Roadmap

Features to add, in the order they're planned to ship. Each step is one
release, with the version it's proposed for. Not a commitment: each one
gets its own design doc and plan when work on it starts.

From 0.35 the order comes from `docs/plan-review-priorities.md`, two
reviews of Monk at 0.34: one by an experienced Rails developer, one by a
developer who builds with coding agents. The features are there; what's
next is making an app easy to build, check and trust, for a person and
for their agent.

## Releases

1. **0.35: Working with an agent, the cheap fixes.** No new API.
   Built (2026-12-15, `docs/plan-0-35.md`). Left: the plan's "Done
   when", with an agent in a fresh app.
   - **The guides in the gem.** The gem ships `lib`, `exe`, README and
     CHANGELOG, not `docs/`, so an agent inside an app can't read the
     guides, and the scaffolded `AGENTS.md` files point to
     `docs/guides/...` paths that don't exist there. Ship the guides,
     and point to them by a path that opens from the app.
   - **Boot errors that say the fix.** Each error Monk raises at boot,
     the Ractor ones first, names the pattern to copy, so an agent
     fixes it in one step.
   - **`bin/check` in every app.** One command: the services the app's
     modules need (Postgres, Redis) are running or it says which aren't,
     the app boots, migrations are applied, the tests pass. One exit
     code: the "done" an agent can trust. Not 0.27's `monk check` of a
     deployment: this is for development.
   - **Reload in development.** `bin/server` restarts the app when a
     file under `app/` or `config/` changes.
   - **`resources`: keep or remove.** It's experimental and the one
     route shape that isn't `verb(path) { block }`. Decide, so there's
     one way to write routes.

2. **Ruby 4.1 support, after its release** (expected 2026-12-25). The
   recheck in `docs/plan-ruby-4-1.md` §7: final NEWS, the suite on 4.0 and
   4.1, Linux/Docker, a load test for per-Ractor GC, then the templates
   and the upgrade guide.

3. **0.36: Routes that need a session unless they say otherwise.** A
   route that forgets its auth check is the mistake a person who doesn't
   read the code won't see. With auth installed, routes require a session
   by default and a public route says so, as `allow_cross_origin: true`
   does for the cross-site check. Replaces `before` filters, which Monk
   doesn't have. Needs a design: the default for apps without auth, and
   how the public routes are listed at boot.

4. **0.37: Test basics.** The tests are what a person trusts when an
   agent wrote the code, so every app should write them the same way: a
   helper for request tests, each test in a transaction rolled back after
   it, and a documented pattern for building rows (no fixtures library).

5. **0.38: Asking the app what it has.** `monk routes --json` (verb,
   path, public or not after 0.36), and the same for settings, installed
   modules and the database schema, so an agent asks instead of reading
   ten files. Machine-readable errors in development may come with it.

## Open checks

Steps left from releases that shipped, run by hand on a real device or
on the benchmark's VM rather than in code.

- **0.24: Live on real phones** (`docs/history/plan-live-networks-presence.md`,
  "A0 still open"). On a deployed app, behind TLS and its proxy, with
  the server log at hand:
  - iPhone with the current client: screen locked, and switched to
    another app, for 1 and 5 minutes, then back.
  - Airplane mode for 30 s, then back.
  - Screen locked for 15 minutes.
  - Why Android DuckDuckGo's socket closed cleanly after 441 s.
- **0.22.1: the WebSocket server's connect ceiling**
  (`docs/history/plan-ws-connect-ceiling.md`):
  - The VM run: the benchmark's S6 at a sweep of connect rates, 25K
    sockets held, on its 8-core VM.
  - The plan's item 10, on each Ruby 4.1 preview and on the release (with
    Ruby 4.1 support above): held 0 / 5K / 15K sockets, `--server-cpus`
    0 / 0-1 / 0-3, and a churn step, recording global GCs and RSS. If
    Ruby's #22454 and #22455 are fixed in 4.1, the WebSocket process
    recommends 4.1 and the plan's items 6 and 9 are dropped; if not,
    item 6 for 4.0, then 9 only if one process at 25K held is still too
    slow.
  - Broadcast latency at 25K sockets (the benchmark's S7 with more
    sockets): the same GC pauses likely slow it.
  - `docs/guides/persistence.md`'s "about 1,350 a second", restated for
    a burst into an empty server, not one already holding thousands.
- **0.28: sign-in on devices**: the "Open checks" of
  `docs/plan-onboarding.md`; and 0.28.2's download route on staging
  (`docs/plan-storage-cache.md`).
- **0.29: first-connect resync and offline on devices**: the "Open
  checks" of `docs/plan-0-29.md`.
- **0.31: installing from any browser on real phones**: step 7 of
  `docs/plan-install-from-any-browser.md`.
- **0.33 and 0.34: real calls** (`docs/history/plan-llm-mcp.md`): Anthropic,
  OpenAI and a local Ollama from a job; Claude Code connected with a token
  to a deployed app.

## To evaluate

Gaps that any real app built on Monk may run into but that need a design
before they become features.

- **PWA banners as app code.** `monk_install` (its sheet worded per iOS
  browser), `monk_open_in_browser` and `monk_offline` are UI and wording
  an app will want to change, and they follow Android and iOS as they
  change: about 660 lines of Ruby and JS. They could become files
  `monk add pwa` copies into the app, the framework keeping the manifest
  check, `sw.js` and `monk_head`'s tags. See
  `docs/plan-review-priorities.md`, "Scope".
- **Upgrading an app made by an older Monk.** `docs/guides/upgrading.md`
  has a section per release since 0.22, and `monk help MODULE --file PATH`
  prints Monk's version of a file. A `monk upgrade` command only if that
  stops being enough.
- **`DATABASE_URL` in the scaffold.** `config/persistence.rb` reads five
  `DB_*` vars, but some hosts hand over a `DATABASE_URL` instead (Fly's
  `fly postgres attach`). Reading it too, with `URI.parse`, would be a
  small change.
- **App stats, for agents and for humans.** Which numbers about a
  running app are worth collecting, and how to expose them: an API for
  agents, and a dashboard or a CLI for humans. Close to 0.38.

## Other work

Not features, but important.

- **A benchmark of a real Monk app.** The same small app on Monk and on
  Puma with Rails or Roda, on the benchmark's VM: requests per second and
  latency, with the database. The number that says whether Ractors are
  worth their constraints. The pool's own load test
  (`docs/history/plan-pg-pool.md`, step 11) measured the pool alone, and
  its script isn't in the repo: this one stays in the repo.
- **Monk vs. Rails analysis**, after the benchmark. What Monk covers,
  what it leaves out, and when to choose one over the other.
  `docs/framework-comparison.md` measures footprint against Sinatra and
  Rails; the two reviews in `docs/plan-review-priorities.md` are a start
  on the rest.
- **A GitHub Pages site for the project**, set up after the Rails analysis.

## Shipped

Each release's details are in `CHANGELOG.md` and its plan.

- **0.22**: recurring jobs, auth housekeeping, the upgrade guide
  (`docs/history/plan-scheduled-jobs.md`, `plan-auth-housekeeping.md`).
- **0.23**: file storage, `Monk::Storage` (`docs/history/plan-storage.md`).
- **0.24**: Live on mobile networks, `Monk::Presence`
  (`docs/history/plan-live-networks-presence.md`).
- **0.25**: PWA and web push (`docs/history/plan-pwa-push.md`).
- **0.26**: plain HTML forms, safe by default, `monk add deploy`
  (`docs/history/plan-forms.md`).
- **0.27**: wrong settings refused at boot, mail and bucket checks, code
  and docs reviews (`docs/history/plan-boot-settings-checks.md`).
- **0.28**: a smoother first sign-in (`docs/plan-onboarding.md`); 0.28.1
  and 0.28.2, cached downloads (`docs/plan-storage-cache.md`).
- **0.29**: Live's first-connect resync, offline level 0
  (`docs/plan-0-29.md`).
- **0.30**: batched topic authorization in Live
  (`docs/history/plan-live-batch-authorize.md`).
- **0.31**: installing from any browser
  (`docs/plan-install-from-any-browser.md`).
- **0.32**: an app can ask Live to refetch its page
  (`docs/plan-live-refetch.md`).
- **0.33**: calling LLMs, `Monk::Llm` (`docs/history/plan-llm-mcp.md`).
- **0.34**: an MCP endpoint, `Monk::Mcp` (`docs/history/plan-llm-mcp.md`).
