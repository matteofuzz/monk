# Plan: 0.35, working with an agent

Status: built (2026-12-15), steps 0-6, one commit each. Left: "Done
when", with an agent in a fresh app made from the local gem. Roadmap 1, from
`plan-review-priorities.md`, "Fix now". Five small items, no new API for
an app's own code. Kept stupid simple: each one is the smallest change
that closes the gap.

## 1. The guides in the gem

**Today.** `monkrb.gemspec` ships `lib exe LICENSE.txt README.md
CHANGELOG.md`. An agent working in an app can't read Monk's guides, and
the scaffolded files send it to paths that don't exist there:
`deploy/agents.md` and `pwa/agents.md` name `docs/guides/...`, and five
`setup.md` files say "in the monk repo".

**Change.**
- The gemspec also ships `docs/guides`, `docs/design`, `docs/adr` and
  `docs/mail-providers.md`: the guides, and the files they link to, so
  their relative links still open. Not `docs/history` or the plans.
- The base `agents.md` gets a section:

  ```
  ## Monk's docs

  The guides of the Monk version this app uses, one per module:
  `$(bundle info monkrb --path)/docs/guides/`. Read the module's guide
  before using it; don't guess from Rails or Sinatra.
  ```

- Every other mention in the templates becomes "Monk's guide
  `docs/guides/X.md`", which that section explains how to open.
- **A test**: every `docs/...` path in a template is a file the gem
  ships. A broken link fails the suite, not an agent.

## 2. Boot errors that say the fix

**Today.** The Ractor errors at boot (`UnshareableRouteError` in
`base.rb`, `UnshareableModelError`, `UnshareableBlockError` from
`StateRactor`, `Auth`, `Presence`, `WebSocket::Server` and Live's
policy, and the shareability checks in `Jobs` and `Mcp`) name what failed
and pass on Ruby's message. Only `StateRactor#update` says what to do.

**Change.** One helper, `Monk::Shareability.explain(error)`, used by
every one of these. It appends a "Fix:" line for the causes Ruby
reports at boot, worded with the code to write:
- the block's `self` isn't shareable (written at the top level of a
  file, or in a method): define it in the class or module body;
- it captures a local variable holding something mutable: make the
  value a frozen constant, or build it inside the block;
- it captures a local variable assigned again later: don't reassign it,
  or use a constant;
- it changes a local variable outside it (`count += 1`): keep state that
  changes in a `Monk::StateRactor` or the database (found while building
  step 2).

A cause it doesn't recognize keeps today's message.

**A constant that isn't shareable** (`LIST = []` read in a route) passes
`make_shareable`: it fails only in the worker, on the request that reads
it. That error gets its Fix line where it's logged with the 500:
`Ractor.make_shareable` the constant where it's defined (a `.freeze`
alone leaves the strings inside mutable). No new boot check (decided
2026-12-15).

The `AGENTS.md` rules section says a constant needs
`Ractor.make_shareable`, and to do what a `Fix:` line says.

**Step 0, done (2026-12-15)**: the messages, from a script, identical on
Ruby 4.0.10 and 4.1.0-preview2:

| Cause | When | Ruby's message |
|---|---|---|
| `self` | boot | `Proc's self is not shareable: #<Proc...>` |
| mutable local | boot | `cannot make a shareable Proc because it can refer unshareable object [] from variable 'list'` |
| reassigned local | boot | `cannot make a shareable Proc because the outer variable 'x' may be reassigned.` |
| changes an outer local | boot | `can not make a Proc shareable because it accesses outer variables (count).` |
| constant | request | `can not access non-shareable objects in constant C::LIST by non-main ractor.` (4.1: `... of a class/module created by another Ractor.`) |

Then a pass over the other errors raised at boot (settings, templates,
modules' `configure`): each says what to set or change. Most already do;
fix the ones that don't.

## 3. `bin/check`

**Today.** "Done" for an agent is `bundle exec rake test`. It doesn't
say a service is down in plain words, and after a new migration the test
database isn't migrated until someone runs
`DB_NAME=<app>_test bin/migrate`.

**Change.** `monk new` writes `bin/check`, five lines around
`Monk::Bin.check` (in `lib/monk/bin.rb`, tested in Monk's suite):
1. Load the app and boot it, inside `Monk::Bin.run`: a service that's
   down, a missing setting or a boot error ends it with what to fix.
2. With postgres installed: apply pending migrations to the test
   database (it's disposable), and list the ones pending in development
   without applying them.
3. Run the tests.

One exit code, 0 only if all three pass. It checks services, it doesn't
start them: starting Docker containers is the machine's business.
`AGENTS.md`: "Run `bin/check` after every change; it's done when it
exits 0". Not 0.27's `monk check` of a deployment.

## 4. Reload in development

**Today.** `bin/server` execs kino, which has no reload, so a change to
a route or a template needs a restart.

**Change.** In development (`MONK_ENV` unset or `development`, in the
environment or `.env`), `bin/server` runs kino under
`Monk::Bin.reload`: it polls the modification times under `app/`,
`config/` and `.env` every half second, and on a change stops kino
(`TERM`) and starts it again. A boot error prints and waits for the next
change instead of exiting. Polling, no gem: an app's files are few.
`--no-reload` turns it off. Staging and production run kino as today.

Only `bin/server`. `bin/jobs` and `bin/websocket_server` keep a manual
restart; add them only if that turns out to hurt.

## 5. `resources`: remove it

Proposed: **remove** (to confirm before step 5). It's marked
experimental, it's the one route shape that isn't `verb(path) { block }`,
no template or known app uses it, and two ways to write routes means
agents mix them. Removing it deletes code (`REST_ACTIONS` and
`resources` in `base.rb`, `test/resources_test.rb`, a section of
`routing.md`). The upgrade guide shows the seven `verb` lines that
replace it.

## Steps

0. Ruby 4.0's and 4.1's shareability messages (item 2), and check the
   `.ruby-version` (4.0.6, not installed here: 4.0.10 is).
1. The guides in the gem, the templates' references, the link test.
2. `Monk::Shareability.explain` and every Ractor error using it; the
   pass on other boot errors.
3. `Monk::Bin.check` and `bin/check`.
4. `Monk::Bin.reload` and `bin/server`.
5. Remove `resources`.
6. Docs: `scaffolding.md`, `routing.md`, `AGENTS.md` sections, CHANGELOG,
   `upgrading.md`'s 0.35 section (copy `bin/check` and `bin/server`, add
   the `AGENTS.md` section, replace any `resources`), version 0.35.0.

Each step with its tests; the suite with 0 skips after each.

## Done when

In a fresh `monk new demo --with postgres,auth`, built from the local gem:
- an agent finds and opens `docs/guides/auth.md` from `AGENTS.md`'s
  instructions alone;
- a route closing over a mutable local fails the boot with a Fix line;
- `bin/check` exits 1 with Postgres stopped, saying so, then 0 once it
  runs, migrating the test database on the way;
- editing a route while `bin/server` runs serves the change on the next
  request, with no restart by hand.
