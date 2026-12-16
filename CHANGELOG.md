# Changelog

## v0.1.1 (2026-12-16)

First version published on Hex. Same public interface as v0.1.0, plus one
OTP 26 fix.

### Fixed
- OTP 26: a capture started right after another capture's owner exited was
  refused the tracer and handler invocation counting while the previous
  capture was still shutting down (19 of 20 attempts in a probe), so it ran
  without dynamic-name discovery or invocation counts (reported as `TS011`).
  This caused an intermittent CI failure of `pipeline_test.exs` on OTP 26.
  Both VM-wide locks now wait up to 1 s for a holder that is exiting.
  A genuinely concurrent second capture on OTP 26 is still refused, after
  that wait.

## v0.1.0 (2026-12-16; tagged, not published on Hex)

First stable release: everything in v0.1.0-rc.1, plus a defined public
interface (STABILITY.md) and the remaining CI gaps closed (final release
audit TS-L10 and TS-L9). From this version on, the public interface follows
Semantic Versioning.

### Added
- STABILITY.md defines what Semantic Versioning covers: the CLI options and
  exit statuses, diagnostic codes and map keys, the `TeleScope` API and the
  documented parts of `Catalog`, `Event`, `EventName`, `CallSite`,
  `Diagnostics`, `Metrics` and `CaptureError`, the JSON schema version 1,
  and the `TeleScope.Discovery.Rule` behaviour. Every module's
  documentation states whether it is public or internal, and the docs group
  internals as "not covered by SemVer". A contract test pins the covered
  functions, fields, callbacks and JSON keys to STABILITY.md.
- `TeleScope.capture/2` documents its covered options directly instead of
  pointing to the internal `TeleScope.Runtime.Capture`.
- End-to-end tests of the mix tasks in a generated umbrella project.

### Changed
- The JSON schema version 1 is now covered by Semantic Versioning (keys are
  only added within version 1); it was previously documented as not stable.

### CI
- New jobs: Elixir 1.16 / OTP 26 and `:telemetry` 1.4.0.
- Dependency security advisories are checked with `mix deps.audit`
  (mix_audit 2.1.5, installed as an escript; not a package dependency).
- GitHub Actions are pinned to commit SHAs, and the Phoenix generator used by
  the smoke test is pinned (`phx_new` 1.8.19).

## v0.1.0-rc.1 (2026-12-16)

First release candidate, following the engineering spike, real-app
validation (VALIDATION.md), the pre-release audit (PRE_RELEASE_AUDIT.md), a
production-readiness pass and the final release audit
(TELESCOPE_FINAL_RELEASE_AUDIT.md). Nothing has been published before this
version; the "Fixed" sections record defects found and fixed during
development.

### Added
- Static discovery from compiled BEAM files: literal, partial and dynamic
  event names, wrapper resolution, handler registrations, Telemetry.Metrics
  definitions, `telemetry_event` declarations.
- Rules: Ecto `telemetry_prefix`, `plug Plug.Telemetry` (both init modes).
- Runtime capture: shape observer, event-name tracer (trace sessions on
  OTP 27+), handler invocation counting.
- Diagnostics, metric suggestions, console and JSON reports.
- `mix telemetry.explore` (`--runtime`, `--serve`, `--app`, `--metrics`,
  `--format json`) and `mix telemetry.check` (`--strict`).
- Stable diagnostic codes `TS001`-`TS013`, documented in DIAGNOSTICS.md and
  available from `TeleScope.Diagnostics.definitions/0`. Every diagnostic
  has `code`, `title`, `suggestion`, `locations` and `limitation` in
  addition to `check`, `severity`, `event`, `message` and `detail`.
- `TeleScope.Diagnostics.evaluate/2`: pass/fail verdict with strict mode.
- `mix telemetry.check --format json` and `--output`.
- Exit status `2` for invalid usage (unknown options, bad values, positional
  arguments) and when a runtime capture cannot start, distinct from `1`
  (failing diagnostics).
- Diagnostics `TS012 scan_error` (missing ebin directories, unreadable or
  unanalysable modules, failing rules) and `TS013 runtime_only_event`
  (events that fired but that static discovery did not predict, linked to
  the matching partial pattern).
- `TS003` suggests the observed measurement closest to the one a metric
  reads (`:duration_ms` -> `:duration`).
- `TeleScope.CaptureError` with actionable messages.
- `--app` also filters the JSON report of `mix telemetry.explore`.
- CONTRIBUTING.md; end-to-end CLI tests against a generated project
  (`mix test --include integration`), including a cold-build test; tests
  for capture lifecycle, concurrent captures, duplicate handler
  registration, reporters and every diagnostic.

### Changed
- `mix telemetry.check` prints one block per diagnostic (code, event,
  problem, location, suggestion) and a result line, instead of one line
  per diagnostic followed by `** (Mix) telemetry.check failed`.
- "Did you mean" hints moved from `message` to `suggestion`.
- Limitations never fail `--strict` and are always shown: `no_debug_info`
  is a warning only for the project's own modules (info for dependencies),
  and `capture_limited` is info.
- With `--format json` and no `--output`, the project is compiled with a
  quiet shell and progress messages go to stderr. Output that Mix prints
  while compiling stale dependencies *before* the task starts (cold builds,
  dependency updates, `path:` dependencies) still goes to stdout; use
  `--output FILE` for machine-readable output (README, LIMITATIONS).
- If the VM refuses the tracer (e.g. a second capture on OTP 26), the
  capture continues with the observer only and reports `TS011`, instead of
  failing. Invalid tracer options still fail the start.
- Scan results are ordered deterministically: repeated runs produce
  identical reports and diagnostics.
- `--duration`, `--serve` and `--no-trace` without `--runtime` print a note
  instead of being silently ignored.
- `TS005 sensitive_key`: `token`, `auth`, `cookie` and `pwd` are flagged
  only as the last word of a key (`access_token`, `basic_auth`), the plural
  `tokens` is no longer flagged. `prompt_tokens`, `total_tokens`,
  `token_count`, `auth_method`, `cookie_count` and similar keys no longer
  fail `--strict` (final audit TS-M3).
- A call-site rule (`on_call/3`) that raises is now reported as `TS012`
  instead of being ignored silently (final audit TS-M1).

### Fixed during real-app validation (VALIDATION.md)
- Telemetry.Metrics `measurement:` was ignored and a function in any option
  discarded `event_name:` (21 false warnings on hexpm) (V1).
- Rules can declare optional measurements; Ecto's `idle_time`,
  `queue_time`, `decode_time` no longer produce warnings when absent (V2).
- `consumer_without_emitter`: generic patterns (`[**, :start]`) no longer
  hide missing emitters; consumers in dependencies are `info`, consumers in
  the project's own apps are warnings (`:project_apps` option). This exposed
  a real never-firing handler in plausible/analytics (V3).
- "Did you mean" suggests span-naming slips such as
  `[:oban, :notifier, :exception]` -> `[:oban, :notifier, :notify, :exception]` (V4).
- Literal defaults of `Map.get/3`, `Keyword.get/3`, `Application.get_env/3`
  (and Erlang equivalents) are evaluated as possible event names (V5).

### Fixed during the pre-release audit (PRE_RELEASE_AUDIT.md)
- Tracer: a burst of one new hot event could queue ~240k messages and trip
  the breaker. Suppression is now installed asynchronously, a trace-control
  word gate stops unknown-name messages under pressure, and the message path
  is preloaded (R2).
- Tracer (OTP 26): a second concurrent legacy tracer silently went blind when
  the first stopped; it is now refused with `{:error, {:already_tracing, pid}}` (R1).
- Capture: an observer crash crashed the capture and the catalog merge (R3, R4).
- Static: `raise`/`throw` branches produced spurious dynamic patterns (R5).
- Security: the debug_info backend named inside a `.beam` file was called
  without restriction; only OTP/Elixir backends are now allowed (R6).
- Static: name construction with many alternatives grew exponentially (R7).
- Diagnostics: sensitive-key detection matched substrings (`author_id`,
  `passenger_count`), failing `--strict` CI on innocent keys.

### Fixed during the production-readiness pass
- `TS004 inactive_handler` could warn about a handler picked up
  mid-capture for an event that fired before counting started (for
  example startup events under `--runtime`). It is now a warning only when
  the event fired after counting for the handler began.
- `TeleScope.capture/2` and the mix tasks crashed with a `MatchError` when
  a capture could not start; `stop_capture/2` exited the caller when the
  capture had already stopped.
- A tracer crash during a capture was reported as `{:error, :not_running}`
  instead of the crash reason.
- A configuration rule (`config_events/1`) that `throw`s or `exit`s
  (instead of raising) broke the scan. (Call-site rules were not covered
  by this fix; see below.)
- `TeleScope.report/2` crashed with a `CaseClauseError` on an unknown
  format; it now raises an `ArgumentError` that names the valid formats.

### Fixed during the final release audit (TELESCOPE_FINAL_RELEASE_AUDIT.md)
- A call-site rule whose `on_call/3` throws or exits crashed the scan and
  the process that started it; one that raised was ignored without a
  diagnostic. Both, and an invalid return value, are now isolated per call
  site and reported as a `TS012` limitation naming the rule; all other
  results are kept. Per-module analysis failures of any kind (raise, throw,
  exit) are isolated as well (TS-M1).
- `TS005` false positives on LLM usage counters and descriptors (TS-M3).
- The CLI integration tests failed depending on test order: a `path:`
  dependency inherits the project's `_build/ENV/.mix/compile.lock`, so after
  any compilation Mix regenerated TeleScope's `.app` on the next invocation
  and printed that to stdout before the JSON. The fixture now compiles its
  dependencies before asserting on stdout (TS-M5).
- When several call-site rules watched the same MFA, only the last one was
  called. Every rule is now called, in the order given, and a failing rule
  does not stop the others (TS-L11).
- OTP 26: a second concurrent capture reset the first capture's
  `call_count` counters (a false `TS004` warning under `--strict`) and
  removed them when it stopped (counts lost). Invocation counting on OTP 26
  is now exclusive: a capture started while another one counts reports its
  invocation counts as unknown (never 0) with a `TS011` limitation (TS-M2).
- A capture longer than the tracer's 10-minute maximum failed with a raw
  `{:duration_too_long, ...}` tuple; `TeleScope.CaptureError` now explains
  the limit and the alternatives (`trace: false` / `--no-trace`,
  `tracer: [allow_long: true]`), and both tasks document it (TS-L3).
- An application that failed to boot under `--runtime` made the task exit
  `1`, the status for failing diagnostics; it now exits `2` with the reason
  (TS-L4).
- Erlang/OTP 26+ is now enforced: the mix tasks exit `2` and runtime capture
  returns `{:error, {:unsupported_otp, release, 26}}` on older releases,
  which were installable but never tested (TS-L8).

### CI
- Installs Hex and rebar3 explicitly, runs the integration tests, fails on
  test compile warnings, checks for unused locked dependencies and retired
  packages, lists the Hex package contents, and verifies that
  `mix telemetry.check --format json` on stdout parses in a fresh Phoenix
  app (with dependencies already compiled).
- `test/audit/repro.exs` (a script) is excluded from test discovery, so
  newer Elixir versions do not warn about it under `--warnings-as-errors`.
