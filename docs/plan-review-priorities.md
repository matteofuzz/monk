# Review priorities

Merged from two critical reviews of Monk at 0.34 (2026-12-10): one from an
experienced Rails developer, one from a developer who builds with coding
agents and doesn't write code. Target says who each item mainly serves.
Not decided yet: this is the input for choosing what comes next.

## Chosen

### Fix now (cheap, no new API)

| # | Item | Target |
|---|---|---|
| 1 | Ship the guides in the gem, and fix the `docs/guides/...` links in the scaffolded `AGENTS.md` files, which point to files that don't exist in an app | agent |
| 2 | Boot errors that include the fix, with the pattern to copy, especially the Ractor ones | agent |
| 3 | `bin/check`: start or check the services (Postgres, Redis, floci), boot the app, apply migrations, run the tests, one exit code | both |
| 4 | Dev reload: restart the server when a file changes, in `bin/server` | human |
| 5 | Decide on `resources`: keep it for good or remove it, so there's one way to write routes | both |

### Next (needs a design and a plan)

| # | Item | Target |
|---|---|---|
| 6 | Routes require auth by default, public ones named explicitly (instead of `before` filters) | human |
| 7 | Test basics: a request helper, a transaction rollback per test, a factory pattern | both |
| 8 | `monk routes --json` and similar introspection (settings, modules, schema) | agent |
| 9 | A benchmark of a real Monk app vs. Puma with Rails or Roda, so the Ractor bet has a number | human |

## Left out

| Item | Target | Why |
|---|---|---|
| Validations, a mini-ActiveModel | human | The `errors_for` pattern is documented; agents follow it |
| `before` filters | human | Replaced by #6 |
| Named routes and path helpers | human | Agents write the strings at no cost; tests catch renames |
| Form helpers (`form_with`, error markup) | human | Plain `<input>`s are cheap for agents and easy to review |
| `db:rollback` / `db:status` workflow | human | Nice to have, not blocking |
| i18n and time zones | both | No app needs them yet |
| A "5-minute tour" on top of the guides | human | Agents prefer the precise docs |
| Cut the comparison doc to one table | human | Cosmetic |
| Scope drift: PWA banners at app level, not framework level (see below) | both | Not decided: a candidate to move, and a filter for future features |
| Copy-paste `StateRactor` pattern in the guide | both | Mostly covered by #2 |
| The persistence pool (540 lines) under load | both | Already load-tested (`docs/history/plan-pg-pool.md`, step 11); the script isn't in the repo, so it can't be rerun |
| Settings are always Strings, no coercion | both | Minor: `Integer(...)` works |
| 37 old `.gem` files in the repo root | human | Housekeeping, a minute's work |
| Postgres only | human | A deliberate stance |
| Machine-readable logs and errors in development | agent | Useful, after #8 |
| `AGENTS.md` sections versioned with the gem (pre-1.0 API churn) | agent | Mostly covered by #1 and the upgrade guides |

## Scope: framework level or app level

Not decided. What the reviews saw as app level inside the framework:

- **PWA banners.** `monk_install` (its sheet worded per iOS browser),
  `monk_open_in_browser` (Brave, in-app browsers) and `monk_offline`:
  `lib/monk/pwa/helpers.rb` (163) and `client/register.js` (243),
  `platform.js` (94), `offline.js` (166). This is UI, wording and
  browser-by-browser behavior that an app will want to change and that
  changes as Android and iOS do. They could become files `monk add pwa`
  copies into the app, which owns them from then on. The framework would
  keep the manifest check at boot, serving `sw.js` and `monk_head`'s tags.
- **Presence's away state.** Smaller case: it depends on Live knowing
  whether a page is visible, which belongs in the framework. Keep as is.
- **Persistence is not a scope question.** Raw `pg`, hashes instead of
  an ORM, and Postgres only are deliberate and belong in the framework.
  The connection pool for Ractors (`lib/monk/persistence/pool.rb`, 540
  lines) is the most complex code in Monk, and it was load-tested on
  2026-10-05 (`docs/history/plan-pg-pool.md`, step 11): up to 6,500
  calls/s and 2,000-socket reconnect storms with no failures. Left open:
  the script stayed out of the repo, and 25K sockets were not measured.
