# Research: an app that looks after itself (spun off as Beast)

Status: spun off, 2026-12-10. Started here as two docs (an agent-ops plan
and a self-evolving-app research note); the work now lives in its own gem,
**Beast** (`../beast`, plan in `../beast/docs/plan.md`). Nothing in Monk
changes for it. This file keeps the ideas and asks one question: does
Beast fit Monk as it is?

## The ideas

An app with a model can use it on itself, in two ways:

- **Heal:** something breaks (an error, a failed job); the agent
  diagnoses it and fixes the code, or does an ops action from a short
  whitelist (retry a job, flip a flag, tell a human).
- **Evolve:** the app grows what it lacks, from what it receives:
  requests to routes it doesn't have, a data source that changes format.

Beast keeps them apart: heal is on and heads for production; evolve is
off, experimental, and so far only grows a missing route.

## Rules that came out of the research

- **Never `eval` code into a running app without git.** Logs and inputs
  are attacker-controlled (prompt injection becomes code), running code
  drifts from git and between instances, and there's no review. Every
  change is a commit; data (flags, limits) may change live, code goes
  through git.
- **Quarantine what doesn't fit,** don't drop it: an unknown request or
  record is stored (Darklang's "404 traces") and becomes the test the
  proposed code must pass.
- **The model proposes, deterministic checks decide:** the code must
  load, the stored request must replay, tests must pass. Ruby has no
  in-process sandbox (`$SAFE` is gone), so trials run in another process
  or a throwaway class.
- **Gate by risk:** small, low-risk changes may go live; the rest is a
  PR for a human. "Refuse forever" is a remembered decision.
- **Once learned, it's plain code:** the model is out of the loop
  (what separates this from "the LLM answers every request").

## Prior art, in one line each

- Self-adaptive systems (MAPE-K loop); **SelfEvolve** (SEAMS 2026): LLM
  writes, tests in a sandbox and hot-loads new code
  ([arXiv](https://arxiv.org/abs/2604.16314)).
- Ruby toys filling `method_missing` with LLM code: self_agency, sloprb,
  eager_beaver. Method level, not app level.
- **Darklang:** unknown routes become traces a human turns into handlers
  ([docs](https://docs.darklang.com/discussion/trace-driven-development)).
- Self-healing data pipelines: LLM diagnoses, validation and quarantine
  decide; the counterpoint is data contracts at intake
  ([VentureBeat](https://venturebeat.com/ai/why-ai-shouldnt-be-the-one-repairing-your-data-pipelines)).
- Self-Healing LiveViews (Dockyard, Elixir): the BEAM reloads code
  live, like Ruby can.

What looked new: an API that grows from demand with an accept/refuse
memory, and a framework whose own evolution is reviewable commits.
That's Beast.

## What Beast is now

A Rack gem for Sinatra and Rails (about 1.5k lines):

- **Brainstem:** loads the app's files, reloads them (`remove_const` +
  `load`), applies each change as a transaction (write, reload, replay
  the request, commit, or put the old file back).
- **`BEAST.md`:** guidance for the model plus enforced paths and limits.
- **Live mode:** the checkout sits on `beast/live`; every change is a
  commit with its cause in trailers, pushed as one PR.
- **Next: `propose` mode** for production: the process never edits code;
  it triages the error and saves it as an issue; `beast work` replays it
  in a checkout, writes a failing test, fixes it and opens a PR.

## Does Beast fit Monk?

Monk's model is the opposite of reloading: at boot `freeze!` makes the
routes, error handlers, settings and registries Ractor-shareable, the
route index is built once, and the app runs in several processes with
long-lived Ractors (WebSocket connections, jobs, pools) that captured
those frozen blocks. Monk has no code reloading at all.

Part by part:

| Beast part | In Monk |
| --- | --- |
| Error hook | Fits: Monk's `error` handlers are the same hook. The handler must stay shareable, so it only records the stimulus; the model call can't run inside a worker Ractor holding Beast's locks. |
| Heal, **live** mode | Doesn't fit as is. Reloading one process's class leaves frozen copies in other processes and in running Ractors; Monk's registries are frozen once. |
| Heal, **propose** mode | Fits with no change to Monk: record, then fix out of process in a checkout, PR. |
| Evolve (grow a route) | Doesn't fit live: the route index is frozen at boot. Fits as a PR. |
| Checks | Better than on Sinatra: `freeze!` rejects a non-shareable block, a free check on the model's code. |

So, **no different Monk.** What's needed is a small Monk adapter in the
Beast gem (a "body", like the Sinatra and Rails ones), in two steps:

1. **Propose first:** the `error` handler records the stimulus (a Monk
   job, or an issue); `beast work` fixes it in a checkout, runs the app's
   tests plus a boot with `freeze!`, opens a PR. This is Beast's
   production path anyway.
2. **Live, in development only, by restart instead of reload:** apply the
   change, check it in a child process (boot + `freeze!` + replay), commit,
   then restart the processes. Monk boots fast, so restart is the honest
   "reload" for a Ractor app: no stale frozen copies.

Monk itself adds nothing (lightness): at most a guide page showing the
`error` handler that hands errors to Beast.
