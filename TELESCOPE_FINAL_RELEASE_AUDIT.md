# TeleScope - final pre-release engineering audit

| | |
|---|---|
| **Audited revision** | `ce02708` (branch `audit`), tree-identical to `origin/main` `0c3ee74` (merge of PR #3) |
| **Package version** | `0.1.0-rc.1` (`mix.exs:4`) |
| **Audit date** | 2026-12-14 |
| **Audit host** | Intel i5-1245U (12 threads), 7 GB RAM, Linux 6.6.87.2 under WSL2, 12 schedulers |
| **Scope** | All of `lib/`, tests, CI, packaging, documentation; fixture projects; benchmarks |
| **Method** | Every result below was produced by a command run during this audit, unless it is marked **NOT VERIFIED** or **from CI**. Implementation code was not modified. Nothing was published, tagged or pushed. |

> **Remediation update (2026-12-16).** TS-M1 to TS-M6, TS-L3, TS-L4, TS-L8
> and TS-L11 were fixed on branch `rc1-blocker-remediation`. See
> **section K** for files changed, tests added, commands run and results,
> and the updated recommendation. Sections A-J below are the original
> audit of `ce02708` and are kept unchanged except where marked.

The previous audit documents (`PRE_RELEASE_AUDIT.md`, `SECURITY_REVIEW.md`,
`COMPATIBILITY_REVIEW.md`, `RELEASE_CHECKLIST.md`) were treated as claims to
check, not as evidence.

---

## A. Executive summary

**Status: READY WITH CONDITIONS** for publishing **`0.1.0-rc.1`** as a Hex
pre-release. **NOT YET READY** for `0.1.0`.

Why it is close:

* Every release command passes on the audit host: clean build, compile with
  `--warnings-as-errors`, 167 tests + 2 doctests, format check, docs with
  `--warnings-as-errors`, `hex.audit`, `hex.build`.
* The full suite passes on five Elixir/OTP pairs run locally: 1.15/26, 1.17/27,
  1.19/28, 1.20.1/29.0 and 1.20.5/29.1. GitHub Actions is green on every job
  for the audited commit, including 1.18/27 and `:telemetry` 1.0.0-1.3.0.
* The Mix tasks were run as a user would run them, in an umbrella fixture, a
  GitHub-installed fresh project and the spike Phoenix app. Exit codes, strict
  mode, JSON on stdout, `--output` and `--runtime` behave as documented. The
  README's example output was reproduced exactly.
* Static analysis never loads or executes scanned code: an `@on_load` side
  effect in a scanned module did not run. Malformed BEAM files are classified,
  not crashed on.
* A 20-second capture under ~3.5-5 M telemetry calls/s left nothing behind
  (handlers, trace patterns, trace-control word, persistent terms, processes)
  on OTP 26 and OTP 29, and did not grow VM memory beyond a control run
  without TeleScope.

Why not unconditionally:

1. **Three confirmed correctness defects in the analysis (Medium)** that produce wrong CI
   verdicts or abort a scan: a throwing/exiting discovery rule kills the whole
   scan (TS-M1), concurrent captures on OTP 26 corrupt handler invocation
   counts and raise a false `TS004` warning (TS-M2), and `TS005` flags common
   non-secret keys such as `:prompt_tokens` and `:total_tokens` (TS-M3). Two of
   these contradict claims in the CHANGELOG and the previous audit.
2. **Release documentation is inconsistent (TS-M4).** The CHANGELOG has an
   "Unreleased" section on top of a "v0.1.0-rc.1 (unreleased)" section, claims a
   fix that is only partial, and several audit documents state facts that are
   no longer true (test counts, untested versions, CI never run).
3. **The integration suite is still flaky, and the cause is a user-facing
   defect (TS-M5, TS-M6).** Locally, 5 of 8 full runs on OTP 26 failed in the
   JSON-on-stdout tests. The cause: when Mix compiles dependencies before the
   task starts (always after a clean build, so typically in CI), their
   compile output lands on stdout ahead of the JSON. A cold-cache
   `mix telemetry.check --format json > out.json` therefore writes invalid
   JSON, although the README says stdout carries only the document.

No Critical or High issue was found. No confirmed security vulnerability was
found within the documented threat model (scanning your own `_build`).

---

## B. Verified functionality

"Evidence" names the command or probe executed during this audit. Probe
scripts were kept outside the repository; their outputs are quoted.

| Feature | Verdict | Evidence |
|---|---|---|
| Build: `mix clean && mix deps.get && mix compile --warnings-as-errors` | PASS | Elixir 1.17.0 / OTP 26.1.2: 25 files compiled, exit 0 |
| Test suite | PASS (single run); **flaky on repetition** (TS-M5) | `mix test --include peer --include integration --warnings-as-errors`: **2 doctests, 167 tests, 0 failures** (31.8 s). Repeated 8x: OTP 29 8/8, OTP 26 3/8 (JSON-on-stdout integration tests) |
| Literal / attribute / binding / branch / helper / wrapper name resolution | PASS | `static_discovery_test.exs` (all pass); spike app: 186 events from 840 modules, 48 analysed |
| Dependency scanning | PASS | spike Phoenix app: 36 apps scanned; umbrella fixture: 18 beams incl. `telemetry`, `telemetry_metrics` |
| Umbrella projects | PASS (manual) | Fixture umbrella (`apps/core`, `apps/web` with `Telemetry.Metrics`): `explore`, `check`, `--strict`, JSON, `--runtime` all correct from the umbrella root; both typos (handler and metric) found. No automated test exists |
| Missing debug info | PASS | `TS006` tests; classified `:no_debug_info` |
| Malformed BEAM files | PASS | Probe: empty file, 4 KB random bytes, fake `FOR1` header, directory named `*.beam`, dangling symlink, truncated real beam: 6 errors reported (`:invalid_beam`, `{:file_error, :eisdir}`, `{:file_error, :enoent}`), scan completed |
| Scanned code is never executed | PASS | Probe: module with `@on_load` writing a marker file was scanned: `loaded?=false on_load_ran?=false` |
| Debug-info backend allowlist (R6) | PASS | `audit_regressions_test.exs` R6; code at `beam.ex:81-96` |
| Bounded symbolic evaluation (R7) | PASS | R7 test; probe with 6-parameter and 40-segment names returned partial/dynamic patterns in 2 ms |
| Runtime capture: observer shapes, never values | PASS | `observer_test.exs`, `shape_test.exs`; README snippet run in fixture |
| Tracer discovery of dynamic names | PASS | `tracer_test.exs`; persist probe found a dynamic name (`count=5`) |
| Tracer lifecycle and cleanup (`:kill` of each process) | PASS | tests; soak probe leak check before/after identical on OTP 26 and 29 |
| Bounded mailbox under sustained load | PASS | Soak probe (section F): peak mailbox 35 (OTP 26) and 1,132 (OTP 29), breaker never tripped |
| Handler inspection and invocation counting | PASS on OTP 27+; **defect on OTP 26 with concurrent captures** (TS-M2) | Probe R1/R1b |
| `:telemetry.persist/0` (telemetry 1.4.3) | PASS (functional) | Probe: capture after `persist()` observed 51/51 expected events and a dynamic name; no leaked handlers. Cost: `attach` went from 15 us to 4,538 us after `persist()` with 200 handlers |
| Diagnostics TS001-TS013, codes stable and documented | PASS | `diagnostics_test.exs` (codes, stability, documentation, field contract) |
| `Diagnostics.evaluate/2` strict semantics | PASS | tests; fixture: default exit 0 with 2 warnings, `--strict` exit 1 |
| JSON reports | PASS with `--output` or warm builds; **FAIL on stdout after a clean build** (TS-M6) | Umbrella fixture: `check --format json` on stdout parsed by Python 12/12 times after a forced project recompile; `explore --format json` parsed; `schema_version: 1`. Cold `_build`: invalid (TS-M6) |
| Mix task usage errors -> exit 2 | PASS | Fixture: `--bogus`, `--format xml`, `--duration 0`, `--duration abc`, positional argument, unwritable `--output`: all exit 2 with a one-line message on stderr |
| README "Example diagnostic" | PASS | `spike/demo_app`: `mix telemetry.check --strict` output identical to README, exit 1 |
| README "From IEx or code" snippet | PASS | Run verbatim (shorter durations) in the fixture; `CaptureError` messages as documented; generated `Metrics.to_code/1` output parses |
| README GitHub installation | PASS | Fresh `mix new` project with `{:tele_scope, github: ...}`: `deps.get` pulls only `tele_scope` + `telemetry` (no `ex_doc`), `mix telemetry.check --strict` exit 0 |
| Package build | PASS | `mix hex.build`: 107,520-byte tarball; contents in section G |

---

## C. Outstanding issues

Severity: **Critical** (data loss, security, unusable), **High** (wrong
results in common use), **Medium** (wrong results or crash in a realistic
but narrower situation, or misleading release information), **Low** (edge
case, UX, hygiene).

### TS-M1 - A discovery rule that throws or exits aborts the whole scan - Medium

* **Affected:** `lib/tele_scope/discovery/analyzer.ex:430-435` (`maybe_rule/5`:
  `try ... rescue _ -> []`), `lib/tele_scope/discovery/scanner.ex:255-266`
  (per-module isolation: `rescue` only), `CHANGELOG.md:61`.
* **Problem:** only exceptions from `on_call/3` are isolated. A `throw` or
  `exit` escapes the analyzer task, crashes `Task.async_stream`, and takes the
  calling process down with it.
* **Evidence:** probe with three rules watching the same call:
  `RaisingRule -> {:ok, 1, []}`, `ThrowingRule -> {:scan_process_died, {{:nocatch, :boom}, ...}}`,
  `ExitingRule -> {:scan_process_died, :boom}`. The CHANGELOG says "A discovery
  rule that `throw`s or `exit`s (instead of raising) broke the scan" was fixed;
  that fix covers `config_events/1` only (`rule.ex:55-68`).
* **Why it matters:** `TeleScope.Discovery.Rule` is the documented extension
  point. One faulty third-party rule makes `mix telemetry.check` crash
  instead of reporting `TS012`.
* **Fix:** add `catch kind, reason` to `maybe_rule/5` and to the per-module
  isolation in `Scanner.fixpoint/8`; surface the failure as a `TS012`
  limitation. Correct the CHANGELOG entry.
* **Acceptance:** a test with `on_call/3` that throws and one that exits; the
  scan completes, other call sites are still found, and a `TS012` diagnostic
  names the rule.

### TS-M2 - OTP 26: concurrent captures corrupt handler invocation counts (false TS004 warning) - Medium

* **Affected:** `lib/tele_scope/runtime/handlers.ex:113-139` (`track_more/2`,
  global `:erlang.trace_pattern(mfa, true, [:local, :call_count])`),
  `handlers.ex:174-178` (`stop_tracking/1` removes the global pattern),
  `handlers.ex:94-106` (legacy janitor), consumed by `diagnostics.ex:529-561`.
* **Problem:** on OTP 26, `call_count` patterns are VM-global. A second
  capture that starts while the first is running **resets** the shared
  counter to 0. When the second stops, it **removes** the pattern, so the
  first reads `nil`. The audit's R1 fix made the *tracer* exclusive on OTP 26.
  It did not cover handler tracking, and a second capture still starts (the
  tracer is skipped, handler tracking is not).
* **Evidence (OTP 26.1.2):**
  * B starts and stops inside A: `A observer count=115 A invocations=nil (expected 115)`.
  * B starts after the event fired in A (A's handler really ran 100 times):
    `observer count=100 handler invocations=0` and
    `TS004 warning: Handler "r1b" is attached to [:r1b, :ev], which fired while the handler was being tracked, but its function Q.h/4 was never invoked`.
  * Same probe on OTP 27.0 (trace sessions): `invocations=100`, no TS004.
* **Why it matters:** a false warning fails `mix telemetry.check --runtime
  --strict`. Two captures in one VM (two IEx helpers, a test plus a dev
  session) is the same scenario R1 was meant to make safe.
* **Fix:** make legacy invocation tracking exclusive, like the legacy tracer
  (registered lock; if it is taken, skip tracking, report `invocations: nil`,
  and emit a `TS011` limitation). Alternatively, read
  `:erlang.trace_info(mfa, :call_count)` first and never re-enable or remove a
  counter that this tracker did not create.
* **Acceptance:** an OTP 26-only test (skipped on 27+) starts a second capture
  mid-capture. The first capture's counts are either exact or `nil` with
  `TS011`, never `0`, and no `TS004` warning appears.

### TS-M3 - TS005 flags common non-secret keys and fails `--strict` - Medium

* **Affected:** `lib/tele_scope/diagnostics.ex:216-240`
  (`@sensitive_segments` includes `token`, `tokens`, `auth`, `pwd`, `cookie`).
* **Problem:** whole-segment matching still flags keys that are counters or
  descriptors, not secrets.
* **Evidence:** `sensitive_key?/1` returns `true` for `:prompt_tokens`,
  `:completion_tokens`, `:total_tokens`, `:input_tokens`, `:token_count`,
  `:auth_method`, `:auth_type`, `:pwd`, `:cookie_count`. It correctly returns
  `false` for `:author_id` and `:passenger_count`.
* **Why it matters:** `TS005` is a warning. Any application that emits LLM
  usage measurements (`prompt_tokens`, `total_tokens`) fails
  `mix telemetry.check --runtime --strict`, and users will disable the check
  or strict mode.
* **Fix:** drop `tokens`, `auth` and `pwd` as stand-alone segments; flag
  `token` only in secret-bearing pairs (`access_token`, `refresh_token`,
  `id_token`, `auth_token`, `bearer_token`, `csrf_token`, `api_token`) or when
  it is the whole key; keep `authorization`. Add the keys above to the
  negative regression list in `audit_regressions_test.exs`.
* **Acceptance:** the listed innocent keys return `false`; `:token`,
  `:access_token`, `:api_key`, `:password_hint`, `:client_secret` still
  return `true`.

### TS-M4 - Release documentation is inconsistent or stale - Medium

* **Affected:** `CHANGELOG.md:3` and `:75`, `CHANGELOG.md:61`,
  `COMPATIBILITY_REVIEW.md:11-17`, `LIMITATIONS.md:79` and `:187-193`,
  `RELEASE_CHECKLIST.md:24`, `:27`, `:56`, `PRE_RELEASE_AUDIT.md:118-119`,
  `README.md:322-324`.
* **Problem:**
  * The CHANGELOG has `## Unreleased` above `## v0.1.0-rc.1 (unreleased)`.
    Nothing has been released, so publishing rc.1 with both headings
    misdescribes what rc.1 contains.
  * The CHANGELOG claims the rule `throw`/`exit` fix (see TS-M1).
  * `LIMITATIONS.md:79` gives the tracer cost as "0.35-0.7 us"; README says
    "0.4-1.5 us" and BENCHMARKS.md "0.35-1.5 us".
  * `COMPATIBILITY_REVIEW.md` reports 98 tests (now 167) and lists Elixir
    1.18/1.19 and OTP 28 as "not tested". CI now runs them, and this audit ran
    1.19/28 locally. `LIMITATIONS.md` "Not yet verified" repeats this.
  * `RELEASE_CHECKLIST.md` says CI is "Not yet run on GitHub" and "Merge
    branch `audit`" is open. Both are done (PRs #1-#3, CI runs 5 and 6 green).
  * `PRE_RELEASE_AUDIT.md` lists P2-8 "Mix tasks have no automated tests" as
    Open; `test/integration/cli_test.exs` exists and runs in CI.
  * `README.md:322` says CI covers "Elixir 1.15 to 1.20 with OTP 26 to 29".
    Elixir 1.16 is not in the matrix, and each Elixir version runs on one OTP
    only.
* **Why it matters:** the CHANGELOG, README, LIMITATIONS and BENCHMARKS ship
  in the Hex package and on hexdocs. Contradictory numbers and stale "not
  tested" statements undermine the evidence the project relies on.
* **Fix:** merge "Unreleased" into a dated `## v0.1.0-rc.1` entry; correct the
  TS-M1 claim; use one tracer-cost range everywhere (section F gives fresh
  numbers); mark the previous audit documents as historical, or update their
  status columns; state the actual CI matrix in README.
* **Acceptance:** one CHANGELOG heading per version; `grep -n "0.35-0.7"`
  finds nothing; no document says CI has not run or that 1.18/1.19/OTP 28 are
  untested.

### TS-M5 - The integration suite is flaky; root cause is TS-M6 - Medium

* **Affected:** `test/integration/cli_test.exs` (tests "--format json on stdout
  stays parseable when the project recompiles" and "explore --format json
  lists the project's events"); CI history.
* **Evidence:**
  * GitHub API: run 3 (`1997f21`) failed `telemetry 1.0.0` and
    `Elixir 1.19 / OTP 28`; run 4 (`be79607`) failed `Elixir 1.17 / OTP 27`
    and `Elixir 1.19 / OTP 28`, all in the `mix test` step. Commit `ce02708`
    ("serialize fixture compilation") was followed by only two green runs
    (5, 6).
  * Local repetition, full suite with `--include peer --include integration`,
    8 runs per toolchain with random seeds: **Elixir 1.20.5 / OTP 29.1.3:
    8/8 passed. Elixir 1.17.0 / OTP 26.1.2: 3/8 passed, 5 failed.** All five
    failures are in the two JSON-on-stdout integration tests
    (`MatchError` in `JSONDecoder.decode!/1`). One run overlapped with a
    second test run started during the audit; the other four did not.
    Re-running only `cli_test.exs` failed 1 time in 3.
  * Root cause reproduced outside the test suite (TS-M6): when Mix decides the
    `tele_scope` path dependency must be recompiled before the task starts,
    `==> tele_scope` and `Generated tele_scope app` are printed to stdout in
    front of the JSON document. Why the dependency is sometimes considered
    stale in the fixture was not fully characterised.
* **Why it matters:** the test is right to fail: it detects a real
  user-visible defect (TS-M6) intermittently, and the flakiness hides
  regressions in the timing-sensitive tracer tests that guard the main
  safety property.
* **Fix:** fix or document TS-M6. Then either make the fixture compile all
  dependencies (`mix deps.compile`) in `setup_all`, so the test checks only
  what TeleScope controls, or keep the test as a regression test for an
  actual TS-M6 fix. Re-run the workflow several times before tagging.
* **Acceptance:** 20 consecutive local runs of `cli_test.exs` on OTP 26 and
  OTP 29 pass; at least 5 consecutive green CI runs on `main`.

### TS-M6 - `--format json` on stdout is not valid JSON after a clean build - Medium

* **Affected:** `lib/mix/tele_scope_helpers.ex:65-76` and `:110-119` (quiet shell covers only
  `compile`/`app.config` *inside* the task); `README.md` ("With
  `--format json` and no `--output`, stdout carries only the JSON
  document"); `LIMITATIONS.md` "Mix tasks" (mentions only "the very first run").
* **Problem:** before a task from a dependency can run, Mix loads and, if
  needed, compiles the project's dependencies, including TeleScope itself.
  That output goes to stdout before TeleScope's code runs, so TeleScope
  cannot silence it.
* **Evidence:** fresh project with `{:tele_scope, github: ...}`, `rm -rf _build`,
  then `mix telemetry.check --format json > out.json`: exit 0, and
  `out.json` starts with `===> Analyzing applications...`,
  `===> Compiling telemetry`, `==> tele_scope`, `Compiling 25 files (.ex)`,
  `Generated tele_scope app`, so Python's `json.load` fails at line 1. In
  the integration fixture, 1 of 10 recompiles produced
  `==> tele_scope\nGenerated tele_scope app` before the JSON.
* **Why it matters:** a CI job with a cold `_build` cache, the default case
  for a first run or after a lockfile change, produces unparseable output
  from exactly the command the README advertises for machine consumption.
* **Fix:** in README and both task docs, recommend `--output FILE` for CI
  (or `mix compile` first), and state that dependency compilation output can
  precede the document on stdout. Make the CI smoke job reproduce the cold
  case. Optionally, wrap the document in a sentinel line, or have the tasks
  print a hint to stderr when stdout is not a TTY and `--output` is absent.
* **Acceptance:** README no longer promises a clean stdout unconditionally;
  a CI step runs `--format json` to stdout from a clean `_build` and the
  documented workaround yields parseable JSON.

### TS-L1 - hexdocs source links point to a tag that does not exist - Low

* **Affected:** `mix.exs:58` (`source_ref: "v#{@version}"`); `git tag -l` is empty.
* **Problem / why:** every "View source" link on hexdocs returns 404 until a
  `v0.1.0-rc.1` tag is pushed.
* **Fix / acceptance:** create and push the tag on the published commit at
  publish time; check one hexdocs source link.

### TS-L2 - Local calls union every clause regardless of the arguments - Low

* **Affected:** `lib/tele_scope/discovery/eval.ex:244-272` (`local_call/4`).
* **Problem:** the evaluator unions the return values of all clauses of a
  local function, ignoring which clause the literal argument selects.
* **Evidence:** `recurse(0) -> [:r]; recurse(n) -> [:r | recurse(n-1)]`,
  called as `:telemetry.execute(recurse(3), ...)`, is reported as `[:r]` (a
  literal name that is never emitted) and `[:r, **]`.
* **Why it matters:** a spurious *literal* emitter is evidence. It can hide a
  `TS002` typo whose misspelling happens to match, and it adds false
  `TS007`/`TS010` entries. Rare in real code.
* **Fix:** when arguments are literals, keep only clauses whose head patterns
  can match them (literal/atom heads); otherwise degrade to partial.
* **Acceptance:** the example above yields `[:r, :r, :r, :r]` or a partial
  pattern, never `[:r]`.

### TS-L3 - `--duration` above 10 minutes fails with a raw tuple - Low

* **Affected:** `lib/tele_scope/capture_error.ex:30`, `lib/tele_scope/runtime/capture.ex:121-140`, Mix task docs.
* **Evidence:** `mix telemetry.check --runtime --duration 700000` exits 2 with
  `runtime capture failed: {:duration_too_long, 700000, 600000}`. The 10-minute
  cap is not mentioned in either task's `--duration` documentation, and the
  CLI cannot pass `allow_long`.
* **Fix:** add a `describe/1` clause ("at most 600000 ms; pass
  `tracer: [allow_long: true]` from code"); document the cap in both tasks.

### TS-L4 - Application boot failure under `--runtime` exits 1 - Low

* **Affected:** `lib/mix/tele_scope_helpers.ex:102`.
* **Evidence:** an app whose `start/2` raises: `mix telemetry.check --runtime`
  exits **1**. README defines 1 as "failing diagnostics were found" and 2 as
  "TeleScope could not run".
* **Fix:** rescue the `app.start` failure, stop the capture, print the reason,
  and exit 2; document it.

### TS-L5 - Umbrella diagnostic locations are relative to the child app - Low

* **Affected:** `lib/tele_scope/discovery/call_site.ex:45-46` (file as recorded in debug info).
* **Evidence:** fixture umbrella: `Location: lib/core.ex:8` and
  `lib/web.ex:6`, which do not exist relative to the umbrella root where the
  task runs.
* **Fix:** for umbrella children, prefix the app's path (`apps/core/...`).

### TS-L6 - The tracer gate bit is shared without reference counting - Low (potential)

* **Affected:** `lib/tele_scope/runtime/tracer.ex:516-558` (`close_gate`,
  `open_gate`, `set_gate_bit`, `clear_gate_bit`), janitor at `:459-481`.
* **Problem:** on OTP 27+, concurrent session tracers share bit 20 of the
  VM-global trace control word. One tracer opening its gate, or the janitor of
  a killed tracer, clears the bit while another tracer still depends on it.
  A tracer blinded by another tracer's gate reports `gated_ms: 0`, so
  `TS011` does not mention the pause.
* **Evidence:** code review only. A two-tracer flood probe was inconclusive
  because the second tracer hit `max_names` first.
* **Fix:** count gate holders (an `:atomics` counter in a persistent term) and
  clear the bit only when the count reaches zero. Record time spent with the
  bit set, not only time this tracer closed it.

### TS-L7 - Static analysis has no per-module time budget - Low (potential)

* **Affected:** `lib/tele_scope/discovery/scanner.ex:290-294`
  (`timeout: :infinity`), `:262` (`rescue` only).
* **Problem:** R7 bounds the known exponential path. An unforeseen
  pathological module would still hang a CI job forever instead of becoming a
  `TS012` entry.
* **Fix:** per-module timeout (`on_timeout: :kill_task`), catch all kinds,
  report the module.

### TS-L8 - OTP 26+ is stated but not enforced - Low

* **Affected:** `mix.exs:11` (`elixir: "~> 1.15"`); README "Requirements".
* **Problem:** Elixir 1.15/1.16 also run on OTP 24/25, which were never
  tested. Installation succeeds there and failures would be undiagnosed.
* **Fix:** check `System.otp_release()` in the Mix tasks and
  `TeleScope.capture/2`, with a clear message.

### TS-L9 - CI coverage gaps - Low (FIXED for 0.1.0, see section L)

* No Elixir 1.16 job anywhere (CI or local). Each Elixir version runs on one
  OTP release only.
* No automated umbrella test (verified manually in this audit only).
* `:telemetry` 1.4.x is covered only through `mix.lock` (1.4.3).
* Actions are pinned by tag, not SHA. The smoke job installs the latest
  `phx_new` unpinned, so a generator change can break CI independently of
  TeleScope.
* No dependency advisory scan beyond `mix hex.audit` (retired packages).
* The integration tests run the tasks in subprocesses, so `mix test --cover`
  reports 10-23 % for the Mix modules although they are exercised end to end.

### TS-L10 - Public API boundary and JSON schema stability are undecided - Low (for rc), blocking for 0.1.0 (FIXED, see section L)

* Every module is public and documented. Discovery internals are grouped as
  "Internals (unstable)" but not hidden (`@moduledoc false`).
* `TeleScope.Discovery.Rule` exposes Erlang abstract forms to third-party
  code, which ties the extension API to OTP's abstract format.
* `LIMITATIONS.md` says "The JSON schema (version 1) is not stable yet", while
  `mix telemetry.check --format json` is advertised for CI consumption.
* **Fix:** before 0.1.0, decide and document which modules, functions and
  JSON fields are covered by SemVer; hide or mark the rest.

---

## D. Compatibility matrix

`mix.exs` declares `elixir: "~> 1.15"` and `{:telemetry, "~> 1.0"}`; it does
not constrain OTP. README states OTP 26+.

### Elixir / OTP

| Elixir | OTP | Tracing backend | Local (this audit) | GitHub Actions (run 6, `0c3ee74`) |
|---|---|---|---|---|
| 1.15.8 | 26.1.2 | legacy | **PASS** 167 + 2 doctests, compile `--warnings-as-errors` clean | PASS (1.15 / 26) |
| 1.17.0 | 26.1.2 | legacy | **PASS** (primary host toolchain) | - |
| 1.17.0 | 27.0 | sessions | **PASS** | PASS (1.17 / 27) |
| 1.18.x | 27 | sessions | NOT VERIFIED locally (not installed) | PASS (1.18 / 27) |
| 1.19.7 | 28.5.0.10 | sessions | **PASS** | PASS (1.19 / 28) |
| 1.20.1 | 29.0 | sessions | **PASS** | PASS (1.20 / 29) |
| 1.20.5 | 29.1.3 | sessions | **PASS** | - |
| 1.16.x | any | - | **UNTESTED** | **UNTESTED** |
| 1.15-1.16 | 24, 25 | - | **UNTESTED** (installable: OTP not constrained) | **UNTESTED** |
| 1.17 | 25, 28 | - | UNTESTED | UNTESTED |
| 1.18 | 25, 26, 28 | - | UNTESTED | UNTESTED |
| 1.19 | 26, 27 | - | UNTESTED | UNTESTED |
| 1.20 | 27, 28 | - | UNTESTED | UNTESTED |

Rows marked UNTESTED list combinations that were not run; whether each one is
officially supported by that Elixir release was not checked by this audit.

All local runs: `mix test --include peer --include integration --warnings-as-errors`,
isolated `MIX_BUILD_ROOT` per pair, identical result "2 doctests, 167 tests, 0 failures".

### `:telemetry`

| Version | Local | CI |
|---|---|---|
| 1.0.0 | NOT VERIFIED | PASS (one test skipped by design: no handler-failure event before 1.1) |
| 1.1.0, 1.2.1, 1.3.0 | NOT VERIFIED | PASS |
| 1.4.3 (lock) | **PASS** (all local runs) | PASS (main matrix) |
| 1.4.3 + `:telemetry.persist/0` | **PASS functionally** (probe); no automated test | - |
| 1.4.0-1.4.2 | UNTESTED | UNTESTED |

### Other environments

| Environment | Status |
|---|---|
| Linux (WSL2) | Verified (this host) |
| Linux (ubuntu-24.04) | CI |
| macOS, Windows | UNTESTED |
| Umbrella projects | Verified manually (fixture); no automated test |
| Phoenix (fresh `mix phx.new`) | CI smoke job (static `--strict` and JSON) |
| Phoenix spike app (SQLite) | Verified (static check reproduces README) |
| Postgres-backed `--runtime --serve` | UNTESTED by this audit (VALIDATION.md reports earlier runs) |

---

## E. Security findings

**Threat model** (agrees with `SECURITY_REVIEW.md`): TeleScope is a development
tool. It reads the compiled output of the user's own project, and, only when
explicitly asked, observes the running VM for a bounded time. Code already
running in the VM is out of scope. Dependencies are compiled from source by
the user's own toolchain, and a hostile dependency can already execute code at
compile time, so crafted `.beam` files are only a meaningful attacker input
when someone scans a directory they did not build.

### Confirmed vulnerabilities

**None** within the threat model.

### Potential risks (accepted or low)

| ID | Risk | Location | Evidence | Assessment / remediation |
|---|---|---|---|---|
| SEC-1 | **Atom table exhaustion** from crafted `.beam` files | `analyzer.ex:408` (`String.to_atom/1` on `Telemetry.Metrics` names), `rules/ecto.ex:64` (repo module segments), `scanner.ex:148` (ebin directory names), plus atoms created by `:beam_lib`'s `binary_to_term` when decoding debug info | Probe: one 106 KB beam with a 20,000-segment metric name -> **20,129 atoms created** by the scan. At that rate ~52 such files exhaust the default 1,048,576-atom table and crash the VM. The index pass alone created only 93 atoms for a beam holding 20,000 atoms | Accepted and documented (`LIMITATIONS.md` "Trust boundaries"). Recommendation: cap metric-name segments (for example 32 segments of at most 255 bytes) before `String.to_atom/1`; document "never scan untrusted directories" in the README itself, not only in LIMITATIONS |
| SEC-2 | **Decompression or deep-term DoS** through `binary_to_term` in `:beam_lib` | `beam.ex` (`:beam_lib.chunks/2`, `all_chunks/1`) | Code review (OTP decodes the `Dbgi`/`Attr` chunks with plain `binary_to_term`) | Out of model for `_build`. No `[:safe]` option is available through `beam_lib`. Same remediation as SEC-1 (trust boundary) |
| SEC-3 | **Calling a backend named by the file** | `beam.ex:81-96` | R6 test; allowlist `[:elixir_erl, :erl_abstract_code]` + opt-in `config :tele_scope, :debug_info_backends` | **Mitigated.** The opt-in list is application config, so it is trusted |
| SEC-4 | **VM-global tracing state** (OTP 26 `erlang:trace(:all, ...)`, global patterns on `telemetry:execute/3`, trace-control-word bit 20, `call_count` patterns) | `tracer.ex:349-373`, `:548-558`, `handlers.ex:125` | Soak probe: all restored after stop; kill tests pass | Integrity issue, not confidentiality: see TS-M2 and TS-L6. Interference with other tracing tools on OTP 26 is documented |
| SEC-5 | **Resource consumption of the observed VM** | `tracer.ex:167` (`Process.flag(:priority, :high)`), observer hot path | Soak: no breaker trip, ETS ~180 KB, no leaks; measured overhead in section F | Acceptable for an opt-in, time-boxed dev tool. Note that after `max_events` the observer handler stays attached and still costs +0.11-0.15 us per call until the capture ends |
| SEC-6 | **Information in reports** (absolute source paths of Erlang modules, handler ids, event names, registered process names) | reporters | Code review | Documented. Recommendation unchanged from SECURITY_REVIEW: optional path redaction for shared JSON |

### Inventory of the functions the audit brief asked about

| Pattern | Occurrences in `lib/` | Verdict |
|---|---|---|
| `binary_to_term/1,2` | **none** directly (only inside OTP's `:beam_lib`) | see SEC-1/SEC-2 |
| `String.to_atom/1` | `analyzer.ex:408` (scanned metric names), `rules/ecto.ex:64` (repo names), `scanner.ex:148` (`_build/*/lib/*` directory names), `tele_scope_helpers.ex:147` (CLI `--app` values) | First two: SEC-1. Third: bounded by directory count. Fourth: trusted CLI input. Safe in model |
| `:erlang.binary_to_atom/2`, `list_to_atom` | none | - |
| `Code.eval_string/1`, `Code.eval_quoted/1` | none | - |
| Dynamic module calls | `beam.ex:90` (`Code.ensure_loaded?(backend)` after the allowlist check), `analyzer.ex:116` / `scanner.ex:72` / `rule.ex:57` (rule modules supplied by the caller), `tracer.ex:94`, `:163`, `:224` (OTP / own modules) | No module named by scanned data is loaded or called. Verified with the `@on_load` probe |
| File operations on scanned paths | `scanner.ex:53` (`File.dir?`), `:58`/`:146` (`Path.wildcard("*.beam")` inside configured dirs), `beam.ex` (`beam_lib` reads) | Read-only, no path construction from file contents, so no traversal vector. Symlinks are followed (a dangling link is reported as `:enoent`) |
| File writes | `tele_scope_helpers.ex:128` (`--output PATH` from the CLI user) | Trusted input |
| `:persistent_term.put` | `observer.ex:241` (one key per observer; erased on stop or by the janitor) | Verified, no leak (soak leak check) |

### Dependency security

* `mix hex.audit`: **"No retired or security advisory packages found"**.
* `mix deps.audit` (mix_audit) and sobelow: **NOT RUN** because neither is
  installed on the audit host. To run: `mix archive.install hex mix_audit`,
  then `mix deps.audit`.
* Runtime dependency surface: `:telemetry` only (1.4.3 in the lock). `ex_doc`
  and its transitive dependencies are `only: :dev` and were confirmed not to
  be fetched by a consumer project.

---

## F. Performance findings

**Environment:** Intel Core i5-1245U, 12 threads, 7 GB RAM, Linux
6.6.87.2-microsoft-standard-WSL2, 12 schedulers, `:telemetry` 1.4.3. WSL2 is
a noisy virtualized host, so bare-metal numbers are **NOT VERIFIED**.

### F.1 Runtime overhead (`bench/runtime_overhead.exs`, unchanged)

N = 200,000 `:telemetry.execute/3` calls per run, 7 runs per configuration;
the script reports min / median / max of the 7 run means. Single process,
small metadata (4 keys). Values are **added ns per call** relative to the
same-run baseline.

| Configuration | OTP 26.1.2 / Ex 1.17.0 (legacy) | OTP 27.0 / Ex 1.17.0 (sessions) | OTP 29.1.3 / Ex 1.20.5 (sessions) |
|---|---|---|---|
| baseline, absolute (median) | 86 ns | 76 ns | 134 ns |
| tracer, name pre-suppressed | +324 min / **+377 median** | +688 / **+997** | +295 / **+317** |
| tracer, 5,000 known names | +353 / +526 | +491 / +521 | +283 / +288 |
| tracer without suppression (worst case) | +475 / +522 | +776 / +845 | +648 / +881 |
| observer (shape recording) | +546 / **+643** | +544 / **+712** | +600 / **+760** |
| observer after `max_events` (no-op path) | +111 / +136 | - | - |
| `call_count` invocation tracking | +41 / +51 | +83 / +100 | +44 / +25 |
| **full capture (observer + tracer)** | +1,396 / **+1,883** | +1,162 / **+1,285** | +992 / **+1,158** |

Large metadata (30 keys, a struct, a 10 KB binary): tracer +438-536 ns
(OTP 26), +343-443 (27), +270-331 (29); observer +1,926-2,047 (26),
+1,993-2,332 (27), +1,514-1,975 (29); full capture +2,612-2,739 (26),
+2,385-2,621 (27), +2,007-2,255 (29).

Concurrency (12 processes, same event, wall-clock ns per event across all
processes, median): observer +447 (26), +323 (27), +297 (29); tracer +264
(26), +204 (27), +120 (29).

### F.2 Latency distribution (added for this audit)

20,000 batches of 100 calls each (2 M calls per configuration); per-call cost
is the batch time / 100, so percentiles describe 100-call windows, not single
calls. Small metadata, single process. Values: absolute ns (added ns).

| Configuration | p50 | p90 | p99 | p99.9 |
|---|---|---|---|---|
| OTP 26 baseline | 103 | 173 | 883 | 2,690 |
| OTP 26 tracer (pre-suppressed) | 525 (+422) | 784 (+611) | 1,963 (+1,080) | 5,799 (+3,109) |
| OTP 26 observer | 858 (+755) | 1,669 (+1,496) | 3,776 (+2,893) | 9,403 (+6,713) |
| OTP 26 full capture | 1,348 (+1,245) | 2,440 (+2,266) | 5,074 (+4,191) | 11,031 (+8,341) |
| OTP 29 baseline | 96 | 270 | 1,414 | 5,789 |
| OTP 29 tracer (pre-suppressed) | 347 (+251) | 614 (+344) | 1,226 | 2,882 |
| OTP 29 observer | 759 (+663) | 1,429 (+1,159) | 3,213 (+1,800) | 7,187 (+1,398) |
| OTP 29 full capture | 1,052 (+956) | 1,896 (+1,626) | 3,424 (+2,010) | 6,932 (+1,143) |

Tail percentiles above p99 are dominated by host noise (the OTP 29 baseline
p99.9 exceeds some instrumented p99.9 values).

### F.3 The previously reported "0.7-1.5 us per telemetry call"

* Reproduced **for the tracer**: median added cost 0.32-1.0 us (small
  metadata) and 0.33-0.54 us (large) across OTP 26/27/29; the 1.0 us case is
  OTP 27.0. This is at or below the 0.7-1.5 us previously reported and inside
  the README's "0.4-1.5 us".
* **A full capture costs more than the README's separate figures suggest.**
  Observer + tracer together add **1.2-1.9 us median** per call with small
  metadata (p99 of 100-call windows: +2.0-4.2 us) and **2.3-2.7 us median**
  with large metadata. On
  OTP 26 the combination costs more than the sum of its parts (+1,883 vs
  +643 + +377). README should state the combined figure, since `--runtime`
  runs both unless `--no-trace` is given.

### F.4 Memory and sustained load

* Observer ETS: 596,408 bytes after 200 events x 5 shapes; +1,992 bytes
  after 100,000 further events of an existing shape (bounded, as claimed).
* **Soak probe** (12 emitters, 20 s, 50 known names, a new dynamic name every
  1,000 calls per emitter, shape churn):

| | OTP 26.1.2 (legacy) | OTP 29.1.3 (sessions) |
|---|---|---|
| telemetry calls | 93.8 M (4.7 M/s) | 101.8 M (5.1 M/s) |
| tracer | `max_names` reached (1,000 names), 1,489 messages, **peak mailbox 35**, no gate closure | `max_names` reached, 1,642 messages, **peak mailbox 1,132**, 1 gate closure lasting **1,024 ms** |
| observer | 1.0 M recorded, 92.8 M counted but not recorded (`max_events`), 0 callback errors, ETS 183 KB | 1.0 M recorded, 100.8 M dropped, 0 errors, ETS 181 KB |
| leak check after stop | handlers 0, trace-control word 0, persistent terms unchanged, no `execute/3` pattern, process count unchanged | same |
| VM memory | 51 -> 63 MB peak, 60 MB end | 65 -> 80 MB peak, 76 MB end |

  A control run **without TeleScope** (same load, OTP 26) grew 51 -> 62 MB.
  The growth comes from the probe's own ~70-120k dynamically created atoms,
  not from TeleScope. Under synthetic load the default `max_events`
  (1,000,000) is reached within the first second, and the default
  `max_names` (1,000) within seconds. Both are by design and reported as
  `TS011`, but the gate pause on OTP 29 (1 s) is far above the "0-100 ms per
  burst" in LIMITATIONS.md.
* **Bounded-mailbox design:** safe under this load. The hard breaker
  (`max_mailbox: 50,000`) never tripped, and the worst peak was 1,132
  messages (~2.4 k in BENCHMARKS' worst case).

### F.5 Static scanning (`bench/static_scan.exs`, unchanged)

| Target | Beams | Analysed | Wall time (min / median / max) | Peak extra memory |
|---|---|---|---|---|
| Spike Phoenix app (36 apps, OTP 26) | 840 | 62 | 132 / **156** / 253 ms | 37.3 MB |
| OTP + Elixir installation (37 apps) | 1,263 | 0 | 265 / 299 / 360 ms | 12.2 MB |

`/usr/bin/time` maximum RSS of the whole benchmark: 226 MB. The 2,600-4,000
module figures in VALIDATION.md (hexpm, changelog.com) were **not
reproduced**: those applications are not on the audit host.

### Not benchmarked

Bare metal; macOS; projects above 1,300 modules; `--runtime --serve` under
HTTP load; `:telemetry.persist/0` overhead beyond the single `attach`
measurement (15 us -> 4,538 us with 200 handlers).

---

## G. Hex.pm checklist

| Requirement | Status | Evidence |
|---|---|---|
| Package name `tele_scope` | PASS | `mix.exs:9`; `https://hex.pm/api/packages/tele_scope` returned HTTP 404 (unclaimed) on 2026-12-14 |
| Version | PASS | `0.1.0-rc.1`, valid SemVer pre-release |
| Description | PASS | present, 167 characters |
| Licence | PASS | `MIT` in metadata, `LICENSE` shipped, MIT text |
| Links | PASS | GitHub and Changelog URLs |
| Maintainers | PASS (not required) | field deprecated by Hex; omitted |
| `files` allowlist | PASS | only `lib/`, `mix.exs`, `.formatter.exs`, `LICENSE` and 9 Markdown files |
| No spike / experiments / bench / validation / test files | PASS | unpacked package inspected |
| No credentials, local paths or personal data | PASS | grep of the unpacked package for home paths, e-mail, key material: no match |
| No build artefacts | PASS | no `_build`, `deps`, `.beam`, `doc/` |
| Dependencies | PASS | runtime `:telemetry ~> 1.0` only; `ex_doc` `only: :dev`, not fetched by consumers (verified) |
| Elixir requirement | PASS (with TS-L8 caveat) | `~> 1.15`; OTP not constrained |
| README / CHANGELOG / LICENSE included | PASS | in package and docs |
| CHANGELOG accurate for the published version | **FAIL** | TS-M4 (two "unreleased" sections, one overstated fix) |
| ExDoc configuration | PASS | `main: "readme"`, grouped extras and modules; `mix docs --warnings-as-errors`: 0 warnings |
| hexdocs source links resolve | **FAIL until tagged** | TS-L1 |
| `mix clean` | PASS | |
| `mix deps.get` | PASS | |
| `mix compile --warnings-as-errors` | PASS | 5 local Elixir/OTP pairs |
| `mix test` | PASS | 167 tests + 2 doctests, all pairs |
| `mix format --check-formatted` | PASS | exit 0 |
| `mix deps.unlock --check-unused` | PASS | exit 0 |
| `mix hex.audit` | PASS | no retired or advisory packages |
| `mix docs` | PASS | exit 0, no warnings |
| `mix hex.build` | PASS | `tele_scope-0.1.0-rc.1.tar`, 107,520 bytes, checksum `2914aedc3f22ef538050e7acedc340056c87198a21230ab02adaa403894226b7` |
| `mix deps.audit` | NOT VERIFIED | tool not installed |
| CI green on the release commit | PASS (from CI), but flaky | run 6 on `0c3ee74`: all 11 jobs succeeded; runs 3-4 failed and local repetition fails (TS-M5) |
| Package unnecessary files | PASS (minor) | `SPIKE_RESULTS.md` and `VALIDATION.md` (design evidence) add ~27 KB; acceptable |

---

## H. Release blockers (prioritised)

### Before `0.1.0-rc.1`

1. **TS-M4** - fix the CHANGELOG (single dated `v0.1.0-rc.1` entry, remove the
   incorrect rule-throw claim or fix TS-M1) and correct the stale
   compatibility and performance statements that ship in the package
   (`LIMITATIONS.md`, `README.md` CI line, BENCHMARKS/README tracer range).
2. **TS-M1** - catch `throw`/`exit` from `on_call/3` and in per-module
   analysis. A two-clause change with a test; it is the documented extension
   point.
3. **TS-M3** - remove the `tokens` / `auth` / `pwd` false positives in
   `TS005`, or downgrade `TS005` to info until fixed. Otherwise `--strict` is
   unusable for apps emitting LLM token counts.
4. **TS-M6** - stop promising clean JSON on stdout: document `--output` (or
   `mix compile` first) for CI in README and task docs.
5. **TS-M5** - make the integration fixture deterministic (precompile its
   dependencies) and confirm 5 consecutive green CI runs.
6. **TS-L1** - tag `v0.1.0-rc.1` on the published commit (at publish time).

TS-M2 (OTP 26 only) may ship in rc.1 **if documented** in LIMITATIONS
("on OTP 26 do not run two captures at once; invocation counts can be wrong").

> **Update 2026-12-16:** items 1-5 and TS-M2 are done (section K). Item 6
> remains, together with a green CI run on the remediated commits (section
> K.8).

### Before promoting to `0.1.0`

1. **TS-M2** - exclusive or non-destructive `call_count` tracking on OTP 26.
2. **TS-M5/TS-M6** - a cold-cache CI step proves the documented JSON
   workflow; 20 consecutive local integration runs pass on OTP 26 and 29.
3. **TS-L10** - decide the SemVer-covered API (modules, `Rule` behaviour,
   JSON schema v1) and hide or mark the rest.
4. **TS-L9** - add an Elixir 1.16 job and an umbrella fixture to the
   integration tests.
5. Re-run on a fresh `mix phx.new` app using the **published** rc package
   (not a path dependency), per RELEASE_CHECKLIST section F.

---

## I. Post-release improvements (non-blocking)

* **Property-based tests** (StreamData as a test-only dependency) would add
  real confidence for `EventName.matches?/2` (splice/var matching against
  generated names), `Eval` (alternative cap never exceeded; `substitute/3`
  preserves literal segments; no crash on generated abstract forms), and the
  JSON encoder (arbitrary terms always produce parseable JSON). BEAM
  *parsing* gains little from it, because it is delegated to `:beam_lib`; a
  small fuzz test of random and truncated chunk tables is enough there.
* TS-L2 (clause-aware local calls), TS-L3 (long-duration message), TS-L4
  (exit 2 on boot failure), TS-L5 (umbrella paths), TS-L6 (gate reference
  counting), TS-L7 (per-module timeout), TS-L8 (OTP check).
* An automated soak test (10-minute capture under load, leak check) and
  benchmark regression thresholds in CI.
* An automated `:telemetry.persist/0` test (functional behaviour verified here).
* Cap segment count and length for scanned metric names (SEC-1).
* Console report: the `handlers=` column counts runtime handlers only and
  shows `0` for events with static registrations; show both.
* Optional path redaction in JSON reports (SEC-6).
* Document the combined capture overhead (section F.3) and the observed
  1-second gate pause under sustained load.

---

## J. Final recommendation

1. **Is TeleScope technically ready for Hex.pm?**
   Ready for a **pre-release (`0.1.0-rc.1`)** once the four rc blockers in
   section H are done. The package builds cleanly, ships only what it should,
   and passes on every Elixir/OTP pair available to this audit plus CI. It is
   not ready for a final `0.1.0`.

2. **Is the current implementation reliable enough for external users?**
   For its main use (static `mix telemetry.check` in CI, and short runtime
   captures on OTP 27+): **yes**, with evidence from the umbrella fixture, a
   GitHub install, the spike app and the soak test. Known wrong-verdict cases:
   rules that throw (TS-M1), LLM token keys under `--strict` (TS-M3),
   concurrent captures on OTP 26 (TS-M2), and JSON on stdout after a clean
   build (TS-M6; `--output` works).

3. **Are the public APIs sufficiently stable?**
   **For an rc, yes; for 0.1.0, not yet decided.** The CLI flags, exit codes
   and diagnostic codes are stable and tested. Library internals are public,
   the `Rule` behaviour exposes Erlang abstract forms, and the JSON schema is
   self-declared unstable (TS-L10).

4. **Are there any critical security concerns?**
   **No.** No confirmed vulnerability. Accepted risks: atom-table exhaustion
   and `binary_to_term` decoding when scanning **untrusted** `.beam` files
   (SEC-1/SEC-2), which is outside the supported use and is documented.

5. **Exact tasks before publishing `0.1.0-rc.1`:**
   1. Merge the "Unreleased" CHANGELOG section into a dated `v0.1.0-rc.1`
      entry and correct `CHANGELOG.md:61` (TS-M4).
   2. Fix `LIMITATIONS.md:79` (tracer cost), `LIMITATIONS.md:187-193` and
      `README.md:322-324` (verified versions and CI matrix); add the TS-M2
      limitation for OTP 26 (TS-M4).
   3. Add `catch` for `throw`/`exit` in `Analyzer.maybe_rule/5` and
      `Scanner.fixpoint/8`, with a test (TS-M1).
   4. Remove the `TS005` false positives, with a regression test (TS-M3).
   5. Document `--output` for CI JSON and fix the integration fixture so the
      suite is deterministic (TS-M5, TS-M6).
   6. Re-run CI several times; confirm all jobs green on the release commit.
   7. Tag `v0.1.0-rc.1` on that commit and push the tag, then
      `mix hex.publish` (maintainer, credentials).

6. **Exact tasks before promoting to `0.1.0`:**
   1. Fix OTP 26 concurrent invocation tracking (TS-M2), with an OTP 26 test.
   2. Five consecutive green CI runs, including a cold-cache JSON step
      (TS-M5, TS-M6).
   3. Decide and document the SemVer-covered API and JSON schema; hide or
      mark internals (TS-L10).
   4. Add Elixir 1.16 and an umbrella fixture to CI (TS-L9).
   5. Validate the published rc in a fresh Phoenix app (`--strict` and
      `--runtime --serve`) from Hex, not a path dependency.
   6. Update the previous audit documents (`PRE_RELEASE_AUDIT.md`,
      `COMPATIBILITY_REVIEW.md`, `RELEASE_CHECKLIST.md`) or mark them
      historical, so the repository has one current status document.

---

## K. Remediation (2026-12-16)

Scope of the first round, as requested: TS-M1, TS-M3, TS-M6, TS-M5, TS-M4
(K.1-K.5). TS-L11 was fixed in a follow-up commit; TS-M2, TS-L3, TS-L4 and
TS-L8 in a second follow-up (K.6). No dependency, version or public
function signature was changed. The work is committed on branch
`rc1-blocker-remediation` (the maintainer asked for commits and pushes); nothing
was tagged or published.

### K.1 Fixed issues

**TS-M1 - Discovery rule failures are isolated (FIXED).**
* Root cause: `Analyzer.maybe_rule/5` used `try ... rescue` only, and the
  scanner's per-module isolation also used `rescue` only. A `throw` or
  `exit` escaped the analyzer task, crashed `Task.async_stream` and the
  calling process. A raise was swallowed with no diagnostic at all.
* Fix: `Analyzer.call_rule/4` catches every kind (`rescue` + `catch kind,
  reason`) and also rejects malformed return values (not a list of
  `{atom, list, map}`). A failure becomes an internal `:rule_error` site
  (`via: {:rule, rule}`). The scanner strips these sites from the results
  and records one `%{module: m, reason: {:rule_failed, rule, message}}`
  error per failing rule, module and message. `Diagnostics.scan_errors/1`
  emits one `TS012` limitation per rule that names the rule, the modules and
  the error. Per-module analysis in `Scanner.fixpoint/8` now uses `catch
  kind, reason`, so an unexpected throw or exit inside analysis is reported
  as `analysis_failed` instead of crashing the scan.
* Behaviour changes: a call-site rule that **raises** now produces a `TS012`
  info limitation (previously silent). `Scanner.Result.errors` and the JSON
  report's `static.errors` can contain the new reason
  `{:rule_failed, rule, message}`. `TS012` never fails `--strict`.

**TS-M3 - Sensitive-key false positives (FIXED).**
* Root cause: `token`, `tokens`, `auth`, `cookie` and `pwd` matched as any
  word of a key, so counters and descriptors were flagged.
* Fix (`Diagnostics.sensitive_key?/1`): unambiguous words (`password`,
  `secret`, `authorization`, `credential`, `ssn`, `cvv`, ...) still match
  anywhere. `token`, `auth`, `cookie`, `cookies` and `pwd` match only as the
  **last** word, where the key names the value itself. `tokens` (plural) is
  no longer a sensitive word. The pairs list is unchanged.
* Verified: not flagged: `prompt_tokens`, `completion_tokens`,
  `total_tokens`, `input_tokens`, `output_tokens`, `token_count`,
  `auth_method`, `auth_type`, `cookie_count`, `token_type`,
  `token_expires_at`, and the camelCase forms. Still flagged: `token`,
  `access_token`, `refresh_token`, `id_token`, `csrf_token`, `api_key`,
  `password_hint`, `client_secret`, `authorization`, `auth`, `basic_auth`,
  `cookie`, `session_cookie`, `pwd`, `secret_key_base`.
* Deliberate trade-offs: `:pwd` alone is still flagged (ambiguous: a password
  abbreviation or a working directory). Pagination cursors named
  `next_token` or `page_token` are flagged (conservative).
* Behaviour change: fewer `TS005` warnings. DIAGNOSTICS.md documents the
  rule.

**TS-M6 - JSON on stdout after a cold build (FIXED in documentation; not
fixable in code).**
* Root cause: before a Mix task from a dependency can run, Mix compiles
  stale dependencies, TeleScope included, and prints that output to stdout.
  TeleScope's code has not started yet, so it cannot silence it without
  redirecting global IO, which the brief excluded. This happens on cold
  builds, after dependency updates, and, for `path:` dependencies, after
  every compilation of the project (see TS-M5).
* Fix: README ("For machine-readable output, use `--output FILE`", plus a
  GitHub Actions example), LIMITATIONS "Mix tasks", both tasks'
  `--format` documentation and the CHANGELOG now state when stdout is clean
  and recommend `--output` (or `mix deps.compile` first). The CI smoke job
  runs `mix deps.compile` before its stdout-JSON step.
* Verified (git dependency, fresh project): cold build + `--output` gives a
  valid file; cold build + `mix deps.compile` first gives valid JSON on
  stdout. New automated cold-build integration test (K.3).

**TS-M5 - Order-dependent CLI integration tests (FIXED).**
* Root cause (traced in Mix 1.17 source): `Mix.Dep` passes
  `inherit_parent_config_files: not scm.fetchable?()`, so a **path**
  dependency inherits the parent project's config files, including the
  parent's `_build/dev/.mix/compile.lock`. Every compilation of the fixture
  moves that file's mtime. On the next Mix invocation the dependency's
  `config_mtime` is newer than its `.app`, so Mix regenerates `tele_scope.app`
  and prints `==> tele_scope` / `Generated tele_scope app` before the task
  runs. Observed directly: the `.app` diff was only `config_mtime`
  (1797278548 -> 1797399691), and only the first invocation after a
  compilation was affected. `setup_all` and the recompiling JSON test both
  compile the fixture, so the stray lines landed in whichever test ran next,
  and the result depended on the seed. The earlier fix ("serialize fixture
  compilation") did not address this.
* Fix (`test/integration/cli_test.exs`): fixture creation moved into
  `create_fixture/1`. `settle_deps/1` runs `mix deps.compile tele_scope`
  (verified not to touch the parent's `compile.lock`) after setup and at the
  start of each test that asserts stdout is pure JSON. The assertions are
  unchanged and no test is skipped. The recompiling test still recompiles
  the project inside the task and requires pure JSON on stdout, which is
  the behaviour TeleScope controls.

**TS-M4 - Release documentation (FIXED).**
* CHANGELOG: one `## v0.1.0-rc.1 (unreleased)` entry. The former
  "Unreleased" content was merged in, and the "Fixed" sections are grouped by
  development phase. The incorrect claim now reads "configuration rule
  (`config_events/1`) ... Call-site rules were not covered", followed by the
  TS-M1 fix. TS-M3, TS-M5 and the stdout caveat are recorded.
* Tracer and combined overhead: README, LIMITATIONS and BENCHMARKS now use
  the final-audit medians (tracer 0.3-1.0 us; full capture 1.2-1.9 us small
  and 2.3-2.7 us large events; p99 up to ~4 us). BENCHMARKS has a new
  section 6 with the re-measured table, and its budget table's tracer row was
  updated. The 1-second gate pause under sustained load is stated in
  LIMITATIONS.
* Compatibility: COMPATIBILITY_REVIEW section 1 lists the verified local and
  CI pairs, with Elixir 1.16 and other pairs as not tested, and states the
  `persist/0` finding. README's CI line names the exact five pairs and the
  telemetry versions. LIMITATIONS "Not yet verified" was rewritten.
* CI status and history: RELEASE_CHECKLIST shows CI runs 1, 2, 5 and 6 green
  and 3 and 4 failed (now explained), the `audit` branch as merged, and the
  tag as open. PRE_RELEASE_AUDIT, SECURITY_REVIEW and RELEASE_CHECKLIST
  carry a "Historical document" banner pointing here. PRE_RELEASE_AUDIT P2-7
  is "Partly done" and P2-8 "Done".
* Not changed: historical numbers inside the old audit bodies (for example
  "98 tests"), which are kept as a record of that audit under the banner.

### K.2 Files changed

| File | Change |
|---|---|
| `lib/tele_scope/discovery/analyzer.ex` | TS-M1: `call_rule/4` (catches every kind, validates results), `:rule_error` sites, `analyze/3` doc |
| `lib/tele_scope/discovery/scanner.ex` | TS-M1: rule-error sites moved into `errors` as `{:rule_failed, rule, msg}`; per-module isolation catches all kinds |
| `lib/tele_scope/diagnostics.ex` | TS-M1: one `TS012` per failing call-site rule. TS-M3: `@sensitive_segments` / `@sensitive_final_segments` |
| `lib/mix/tasks/telemetry.check.ex`, `lib/mix/tasks/telemetry.explore.ex` | TS-M6: `--format` docs (moduledoc only) |
| `test/tele_scope/rules_test.exs` | TS-M1 regression tests (4) |
| `test/tele_scope/audit_regressions_test.exs` | TS-M3 regression tests (3) |
| `test/integration/cli_test.exs` | TS-M5: `create_fixture/1`, `settle_deps/1`. TS-M6: cold-build test (1) |
| `.github/workflows/ci.yml` | smoke job: `mix deps.compile` before the stdout-JSON step |
| `README.md`, `LIMITATIONS.md`, `DIAGNOSTICS.md`, `BENCHMARKS.md`, `CHANGELOG.md`, `COMPATIBILITY_REVIEW.md`, `RELEASE_CHECKLIST.md`, `PRE_RELEASE_AUDIT.md`, `SECURITY_REVIEW.md` | TS-M3/TS-M4/TS-M6 documentation |

`git diff --stat`: 18 files, 540 insertions, 137 deletions (plus this report).

### K.3 Tests added (8)

| Test | Proves | Fails on the original code? |
|---|---|---|
| `rules_test.exs` "call-site rules that fail ... RaisingCallRule / ThrowingCallRule / ExitingCallRule / InvalidResultCallRule" (4) | scan completes in an unlinked process; events in the same module, another module and from a healthy rule survive; exactly one `{:rule_failed, rule, msg}` error and one `TS012` naming the rule and module; `TS012` does not fail `--strict` | **Yes, 4/4** (run against stashed `lib/`) |
| `audit_regressions_test.exs` "TS-M3: counters and descriptors ... are not secrets" | 19 innocent keys incl. camelCase | **Yes** |
| `audit_regressions_test.exs` "TS-M3: LLM usage measurements do not produce TS005; a real token in metadata does" | end to end through `Diagnostics.run/1`: exactly one TS005 (for `access_token`) | **Yes** |
| `audit_regressions_test.exs` "TS-M3: genuinely sensitive keys are still flagged" | 26 secret keys incl. camelCase | No (guards against losing detection) |
| `cli_test.exs` "cold build: dependency compile output precedes the task, --output stays valid JSON" | precondition that the build was cold (`==> tele_scope` and `Generated tele_scope app` on stdout); `--strict --format json --output` exits 1 with a valid document containing the failing TS002; after `settle_deps/1` stdout is pure JSON | n/a (documents current behaviour) |

### K.4 Commands executed and results

Host and toolchains as in the header. Every result below was run on
2026-12-16.

| Command | Result |
|---|---|
| `mix clean` | exit 0 |
| `mix deps.get` | exit 0 |
| `mix compile --warnings-as-errors` | exit 0 |
| `MIX_ENV=test mix test --include peer --include integration --warnings-as-errors` | exit 0, **2 doctests, 175 tests, 0 failures** (was 167 tests) |
| `mix format --check-formatted` | exit 0 |
| `mix docs --warnings-as-errors` | exit 0 |
| `mix hex.audit` | exit 0, "No retired or security advisory packages found" |
| `mix hex.build` | exit 0; 110,592 bytes; checksum `b2d875da2326fc6d09f55a35027a14d93323fd18b5da669829c8f59ec51eb14f`; file list identical to the original audit's package; no local paths |
| `mix test test/integration/cli_test.exs --include integration --warnings-as-errors`, **20x**, random seeds, Elixir 1.17.0 / OTP 26.1.2 | **20 passed, 0 failed** |
| same, **20x**, Elixir 1.20.5 / OTP 29.1.3 | **20 passed, 0 failed** |
| `mix compile --warnings-as-errors` + `mix test --include peer --include integration --warnings-as-errors` on Elixir 1.15.8/OTP 26.1.2, 1.17.0/27.0, 1.19.7/28.5, 1.20.1/29.0, 1.20.5/29.1.3 (isolated build roots) | all compile cleanly; **2 doctests, 175 tests, 0 failures on each of the five pairs** |
| New TS-M1 / TS-M3 tests against the original `lib/` (`git stash push -- lib/`) | TS-M1: 4/4 fail; TS-M3: 2/3 fail (the third is the preservation guard) |
| TS-M6 advice, fresh project with a git dependency | cold + `--output`: valid JSON file; cold + `mix deps.compile` first: valid JSON on stdout |

For comparison, before the remediation: the full suite failed 5 of 8
repeated runs on OTP 26 (all in the stdout-JSON integration tests), and
`cli_test.exs` alone failed 1 of 3.

### K.5 Found during remediation

**TS-L11 - Only one call-site rule runs per watched MFA - Low - FIXED
(follow-up commit).**
`Analyzer.rule_index/1` (`analyzer.ex`) builds `%{mfa => rule}`, so when two
rules list the same MFA in `watched_calls/0`, only the last one is called.
Found while writing the TS-M1 tests (a healthy rule watching the same call
masked the failing one). Default rules do not overlap. Third-party rules can.
Fix: `rule_index/1` now returns `%{mfa => [rule]}` (rules in the order
given, duplicates removed) and `maybe_rule/5` calls each rule through
`apply_rule/7`, so a failing rule (TS-M1 isolation) does not stop the
others. Tests (`rules_test.exs`): "every rule watching the same call
contributes its events" and "a failing rule does not stop another rule
watching the same call" (throw, exit and raise, in both orders). Both fail
against the code of commit `84d8c53` and pass after the fix. Full suite
after the fix: **2 doctests, 177 tests, 0 failures** on Elixir 1.17.0 /
OTP 26.1.2 and 1.20.5 / OTP 29.1.3; `mix compile --warnings-as-errors`,
`mix format --check-formatted` and `mix docs --warnings-as-errors` pass.
The other three local pairs were not re-run for this follow-up.

### K.6 Follow-up fixes: TS-M2, TS-L3, TS-L4, TS-L8 (2026-12-16)

Done after the first remediation commits (`84d8c53`, `ef91204`), on the same
branch.

**TS-M2 - OTP 26 concurrent captures corrupted invocation counts (FIXED).**
* Fix (`lib/tele_scope/runtime/handlers.ex`): on the legacy backend,
  invocation tracking is exclusive. The tracker's janitor process is
  registered as `TeleScope.Runtime.Handlers.LegacyLock`. A tracker started
  while the lock is held is returned *unavailable*
  (`tracker.unavailable == {:already_tracking, pid}`, otherwise `nil`): it
  never touches the VM-global `call_count` patterns, `track_more/2` is a
  no-op, and `invocation_counts/1` returns `%{}`, so its handlers'
  invocations are `nil` (unknown) and `TS004` is not evaluated for them.
  `stop_tracking/1` waits for the janitor to exit, so the lock is free when
  it returns. The capture result carries `invocation_tracking_error`, the
  catalog keeps it in `runtime`, and diagnostics emit a `TS011` limitation
  (`detail.component: :handler_tracking`). OTP 27+ (sessions) is unchanged.
* API: `Handlers.track/1` still returns a tracker map; the `:unavailable`
  key is new. The TS011 definition text and DIAGNOSTICS.md now mention the
  case.
* Test: `capture_lifecycle_test.exs` "a second concurrent capture never
  corrupts the first capture's invocation counts". It reproduces audit probe
  R1b: capture A counts exactly 115, with no TS004. On OTP 26, B reports
  `nil` with a TS011 limitation and no TS004; on OTP 27+, B counts exactly
  10. A capture started after A counts again. Against the previous code on
  OTP 26 it fails with `left: nil, right: 115`. `handlers_test.exs` also
  asserts the lock is released after the owner is killed.

**TS-L3 - Raw tuple for durations above 10 minutes (FIXED).**
`CaptureError.describe/1` explains the limit and the alternatives
(`trace: false` / `--no-trace`, `tracer: [allow_long: true]`); both tasks
document the 600000 ms cap. Test: "a duration above the tracer maximum is
explained, and allowed without tracing" (fails against the previous code).

**TS-L4 - Boot failure under `--runtime` exited 1 (FIXED).**
`TeleScope.Mix.Helpers` runs `app.start` through `start_app/1` (rescue plus
`catch :exit`). On failure it stops the capture, prints "the application
could not be started for the runtime capture:" with the reason, and exits 2.
README, LIMITATIONS and both tasks' "Exit status" were updated. Test:
`cli_test.exs` "--runtime: an application that fails to start exits with
status 2" (a fixture whose `start/2` raises; fails against the previous
code).

**TS-L8 - OTP 26+ not enforced (FIXED).** `Capture.otp_supported?/1`
(minimum 26) is used by `Capture.start/1`, which returns
`{:error, {:unsupported_otp, release, 26}}` (explained by `CaptureError`),
and by `Helpers.check_otp!/2`, which runs before argument parsing in both
tasks and exits 2. `TeleScope.scan/1` itself is not restricted. Tests: three
in `telemetry_tasks_test.exs` (refusal of 24 and 25 with the exact message;
26-29 and the running VM accepted; the capture minimum and error message).
**Not verified end to end on OTP 24/25** (not installed); the decision
function and messages are unit-tested.

**Results after the follow-up** (Elixir 1.17.0 / OTP 26.1.2): `mix clean`,
`mix deps.get`, `mix compile --warnings-as-errors`, `mix format
--check-formatted`, `mix docs --warnings-as-errors`, `mix hex.audit` and
`mix hex.build` all exit 0; full suite **2 doctests, 183 tests, 0
failures**. Full suite with `--include peer --include integration
--warnings-as-errors` on Elixir 1.15.8/OTP 26.1.2, 1.17.0/27.0, 1.19.7/28.5,
1.20.1/29.0 and 1.20.5/29.1.3: compile clean and **2 doctests, 183 tests,
0 failures on each**. `cli_test.exs` (now 9 tests) repeated **10x** with
random seeds: **10/10 on OTP 26.1.2 and 10/10 on OTP 29.1.3**.

### K.6b CI on PR #4 and fixes (2026-12-16)

GitHub Actions on PR #4: run 7 (`84d8c53`) and run 8 (`ef91204`) failed;
run 9 (`27e19ea`) passed every job except one, including Elixir 1.18 / OTP 27,
`:telemetry` 1.0.0-1.3.0 and Elixir 1.15 / OTP 26. Two causes:

* **Smoke job, "JSON on stdout" step (runs 7-9).** The `mix deps.compile`
  added in K.1 did not settle TeleScope as a path dependency. Reproduced
  locally with a fresh `mix phx.new` app: after a full `mix deps.compile`,
  the next task still printed `==> tele_scope` / `Generated tele_scope app`
  before the JSON. The parent's `compile.lock` did not move, so the exact
  Mix trigger was not identified. Running `mix deps.compile tele_scope`
  last, right before the task, settles it. The step now does that, and the
  README, LIMITATIONS and task docs give the same advice for path
  dependencies. The full smoke-step sequence from a clean `_build` passes
  locally (Elixir 1.17.0 / OTP 27.0).
* **`pipeline_test.exs` "full pipeline" (run 8, Elixir 1.15 / OTP 26).** A
  test race that predates the remediation: handlers attached after the
  capture starts are picked up by a 250 ms refresh, and the test slept a
  fixed 400 ms before emitting. Reproduced locally under CPU load (12 busy
  loops): 4 of 15 runs failed at `invocations: 5`. The test now waits until
  the capture counts all three handlers (same assertions). After the fix:
  25 of 25 under the same load.

After these fixes: `mix format --check-formatted`, `mix docs
--warnings-as-errors` and `mix compile --warnings-as-errors` pass, and the
full suite passes on 1.17.0/26.1.2 and 1.20.5/29.1.3. On 1.15.8/26.1.2 one
full run had **1 failure that was not identified** (only the summary was
captured). That run probably overlapped with leftover CPU-load processes
from the pipeline reproduction. The next **23 consecutive full-suite runs**
on 1.15.8/26.1.2 passed.

**CI result after the fixes:** run 10 (`b42f0e1`) passed **all 11 jobs**:
`format, docs, package`, the fresh-Phoenix smoke test, Elixir 1.15/26,
1.17/27, 1.18/27, 1.19/28 and 1.20/29, and `:telemetry` 1.0.0, 1.1.0, 1.2.1
and 1.3.0. It is the first green run on the remediated code; runs 7-9
failed for the two causes above.

### K.7 Not verified

* **Repeated CI runs.** One green run (run 10, `b42f0e1`) so far; the
  TS-M5 acceptance criterion asks for 5 consecutive green runs. Elixir 1.18
  and `:telemetry` 1.0.0-1.3.0 are verified only by that run.
* Elixir 1.16, OTP 24/25 (TS-L8 refusal end to end), macOS and Windows.

### K.8 Remaining blockers

Before `0.1.0-rc.1`:
1. Re-run the workflow on PR #4 until 5 consecutive runs are green (1 so
   far: run 10), or accept the single green run.
2. Merge PR #4.
3. Tag `v0.1.0-rc.1` on the merged commit (TS-L1) and publish.

Before `0.1.0`: TS-L10 (API and JSON stability), TS-L9 (Elixir 1.16 and an
umbrella fixture in CI, SHA-pinned actions), and validation with the
published package in a fresh Phoenix app. Remaining Low findings, not
blocking: TS-L2, TS-L5, TS-L6, TS-L7.

### K.9 Updated recommendation

**READY WITH CONDITIONS for `0.1.0-rc.1`.** Every Medium finding (TS-M1 to
TS-M6) is fixed, as are TS-L3, TS-L4, TS-L8 and TS-L11, each with regression
tests that fail on the code before the fix. The remaining conditions are
procedural: CI is green on PR #4 (run 10, all 11 jobs; more runs are
recommended), followed by merge, tag and publish. **Not ready for
`0.1.0`** until the API and JSON stability decision (TS-L10) and the CI
gaps (TS-L9) are addressed.

Answers to section J, as changed by the remediation:
1. *Technically ready for Hex.pm?* Yes for the rc, after the K.8 steps.
2. *Reliable enough for external users?* The known wrong-verdict cases are
   fixed: failing rules, LLM token keys, flaky JSON tests, overlapping rules
   and OTP 26 concurrent captures. The stdout behaviour is documented.
3. *Public APIs stable?* Fine for an rc, undecided for 0.1.0. No public
   signature changed. The additions are a `{:rule_failed, rule, message}`
   error reason, the tracker's `:unavailable` key, `invocation_tracking_error`
   in capture results, and `{:unsupported_otp, ...}` / exit 2 on OTP < 26.
4. *Critical security concerns?* None (section E unchanged).
5. *Tasks before rc.1:* K.8.
6. *Tasks before 0.1.0:* K.8 "Before `0.1.0`".

---

## L. Preparation for 0.1.0: TS-L10 and TS-L9 (2026-12-16)

Done on branch `v0.1.0-stability`, from `main` after `v0.1.0-rc.1` was
tagged. The package version is unchanged (`0.1.0-rc.1`); bumping it to
`0.1.0` is a release decision for the maintainer.

### L.1 TS-L10 - Public API and JSON stability (FIXED)

* **STABILITY.md** (new, shipped in the package and in the docs) defines
  what Semantic Versioning covers, and what "breaking" means:
  1. the CLI: task names, documented options, exit statuses, but not the
     console text;
  2. diagnostic codes and check atoms, allowed severities, the limitation
     rule and the diagnostic map keys, but not message texts or `detail`;
  3. the Elixir API: `TeleScope` and its documented options, plus the
     listed parts of `Catalog`, `Event`, `EventName`, `CallSite`,
     `Diagnostics`, `Metrics` and `CaptureError`;
  4. both JSON documents (schema version 1), key by key; keys are only added
     within version 1;
  5. the `Discovery.Rule` behaviour, with the caveat that `on_call/3`
     receives OTP-defined abstract forms;
  6. an explicit list of internals: `Discovery.Scanner/Analyzer/Eval/Beam`,
     `Runtime.*`, `Reporters.*`, unlisted functions, and the runtime
     footprint.
* Every module's documentation ends with a **Stability** statement (public,
  partly public, or internal). The ExDoc groups mirror STABILITY.md:
  "Public API", "Mix tasks", "Extension: discovery rules", and "Internals
  (not covered by SemVer)". Internals were not hidden with `@moduledoc
  false`, so no documentation page or function disappears.
* `TeleScope.capture/2` documents its covered options instead of pointing
  to the internal `TeleScope.Runtime.Capture`. README's status note and
  LIMITATIONS ("JSON schema ... not stable yet") were updated.
* **Contract test** `test/tele_scope/stability_test.exs` (6 tests): covered
  functions exist and are named in STABILITY.md; covered `Event` and
  `CallSite` fields exist; the `Rule` callbacks exist; diagnostic maps have
  exactly the documented keys; both JSON documents have exactly the
  documented top-level, event, call-site, pattern, span and diagnostic keys;
  and every pinned key appears in STABILITY.md. On its first run it caught
  `CaptureError.exception/1` and `message/1` missing from the document.
* No public function, option or JSON key was removed or renamed.

### L.2 TS-L9 - CI gaps (FIXED)

| Gap | Change | Verified |
|---|---|---|
| No Elixir 1.16 job | `test` matrix: Elixir 1.16 / OTP 26 | **CI only** (1.16 is not installed locally) |
| No automated umbrella test | `test/integration/umbrella_test.exs` (4 tests): an umbrella with `core` (emitter, booting app) and `web` (handler typo); from the root: default check passes with the TS002 warning, `--strict` exits 1, JSON via `--output` (TS002 `fails_check`, `project_consumer: true`), `explore` lists every child's events, `--runtime` starts the children and observes the boot event | locally, all pairs (L.3) |
| Actions pinned by tag | `actions/checkout@11d5960a...` (v4.4.0), `erlef/setup-beam@54075bcc...` (v1.24.1), `actions/cache@0057852b...` (v4.3.0), each with a version comment | SHAs resolved with `git ls-remote` against the action repositories; YAML parsed; no unpinned `uses:` |
| Unpinned `phx_new` | `mix archive.install hex phx_new 1.8.19` (latest stable on hex.pm on 2026-12-16) | CI only |
| `:telemetry` 1.4.x only via the lock | `telemetry-versions` matrix adds `1.4.0` | job replayed locally in a scratch copy (pin, delete lock, `deps.get`, `mix test --include peer`): **2 doctests, 193 tests, 0 failures, 13 excluded** |
| No dependency advisory scan | `quality` job: `mix escript.install hex mix_audit 2.1.5` then `~/.mix/escripts/mix_audit` (no package dependency) | locally with a throwaway `MIX_HOME`: **"No vulnerabilities found."**, exit 0; this also closes the audit's "`mix deps.audit` NOT VERIFIED" |

Not changed: the action **major versions**. The pinned SHAs are the latest
v4 releases of `checkout` and `cache`, which still target Node 20 and
produce GitHub's deprecation warning (they already run on Node 24).
Upgrading to `checkout` v7 / `cache` v6 is a separate behaviour change and
is listed as a follow-up.

### L.3 Results

| Command | Result |
|---|---|
| `mix clean`, `mix deps.get`, `mix compile --warnings-as-errors`, `mix format --check-formatted`, `mix deps.unlock --check-unused`, `mix docs --warnings-as-errors`, `mix hex.audit`, `mix_audit`, `mix hex.build` (Elixir 1.17.0 / OTP 26.1.2) | all exit 0; package now includes STABILITY.md |
| `mix test --include peer --include integration --warnings-as-errors` (1.17.0 / 26.1.2) | **2 doctests, 193 tests, 0 failures** (was 183) |
| Full suite on the other local pairs; integration tests (CLI + umbrella) repeated | **2 doctests, 193 tests, 0 failures on each of Elixir 1.15.8/26.1.2, 1.17.0/27.0, 1.19.7/28.5, 1.20.1/29.0 and 1.20.5/29.1.3.** `test/integration/` (CLI + umbrella) repeated 5x with random seeds: **5/5 passed on 1.17.0/26.1.2 and 5/5 on 1.20.5/29.1.3** (the OTP 29 runs finished after the 0.1.0 release commit; no failures) |
| GitHub Actions on PR #5 (`fa84a28`) | **all 13 jobs passed**, including Elixir 1.16 / OTP 26, `:telemetry` 1.4.0, the `mix_audit` step (inside "format, docs, package") and the pinned-`phx_new` smoke test; merged as `f566879` |

### L.4 Release of 0.1.0

* **Package validation, instead of a published rc.** The maintainer chose
  to go straight to 0.1.0 without publishing `0.1.0-rc.1` to Hex. The exact
  package (`mix hex.build --unpack` from `main` at `f566879`) was installed
  into a fresh `mix phx.new --database sqlite3` app (Phoenix generator
  1.8.16, Elixir 1.17.0 / OTP 26.1.2):
  * `mix telemetry.check --strict`: exit 0, 86 events from 927 modules,
    0 warnings; `--format json --output` valid (`schema_version` 1).
  * `mix telemetry.check --runtime --serve --duration 20000 --strict`, with
    20 live HTTP requests: exit 0, 0 warnings, no limitations.
  * `mix telemetry.explore --runtime --serve` with live requests observed
    `phoenix.endpoint.init/start/stop`, `phoenix.router_dispatch.start/stop`,
    `bandit.request.stop`, `ecto.repo.init` and `val_app.repo.query` (26).
  * Not covered: Hex's own download and dependency resolution.
* **Version bump** on branch `release-0.1.0`: `@version "0.1.0"`, CHANGELOG
  `## v0.1.0 (2026-12-16)`, README status and Hex installation line. After
  the bump: compile `--warnings-as-errors`, full suite (2 doctests, 193
  tests, 0 failures, Elixir 1.17.0 / OTP 26.1.2), format, docs, `hex.audit`
  and `hex.build` (version `0.1.0`) all pass.
* **Release:** PR #6 merged as `8ebb800` after CI passed on all 13 jobs;
  annotated tag `v0.1.0` points to `8ebb800`.
* **Remaining (maintainer):** `mix hex.publish` from `main`.

Not blocking: TS-L2, TS-L5, TS-L6, TS-L7; GitHub Actions major-version
upgrade (Node 24 actions).

---

## M. OTP 26 lock hand-off: intermittent `pipeline_test` failure (2026-12-16)

**Symptom.** CI on the `v0.1.0` merge commit (`8ebb800`) failed one job:
`test full pipeline` (`test/tele_scope/pipeline_test.exs`) on Elixir 1.16 /
OTP 26. The same code passed on the next commit (`7659c4f`). The CI log needs
GitHub authentication, so it was not read; the cause was reproduced locally
instead. The earlier unidentified local failure on Elixir 1.15 / OTP 26
(section K.6b) is consistent with the same cause.

**Root cause.** On OTP 26 the tracer and handler invocation counting each
hold a VM-wide lock (a registered name). When a capture's owner exits, the
capture shuts down asynchronously, and its tracer and counting janitor
release their names a few milliseconds later. A capture started in that
window was refused both, and ran without dynamic-name discovery or
invocation counts (reported as `TS011`). Probe (Elixir 1.15.8 / OTP 26.1.2,
20 attempts each, a new capture started immediately after the previous
owner was killed):

| | tracer refused | counting unavailable |
|---|---|---|
| before the fix | **19/20** | **18/20** |
| before the fix, after waiting 200 ms | 0/20 | 0/20 |
| after the fix, immediately | **0/20** | **0/20** |

In the test suite, tests that kill a capture's owner left this window open
for the next test. When `pipeline_test` came next, its capture had no tracer
or no counting, and its assertions failed.

**Fix.** `TeleScope.Runtime.LegacyLock` (internal, `@moduledoc false`):
on contention it monitors the current holder and waits up to 1 s for it to
exit before retrying, and gives up only if the holder is still alive after
the wait. Both `Tracer.acquire_lock/1` (legacy backend) and
`Handlers.start_legacy_janitor/1` use it.
* Behaviour change: on OTP 26, a genuinely concurrent second capture starts
  about 1 s later per contended lock, and is then refused as before.
  Documented in LIMITATIONS.
* OTP 27+ is unaffected (trace sessions need no lock).

**Tests.**
* `capture_lifecycle_test.exs` "a capture started right after another
  capture's owner was killed gets tracer and counting": 5 iterations with no
  settling time; asserts no `trace_error`, no `invocation_tracking_error`
  and exact invocation counts. Against the previous lock code on OTP 26 it
  fails with `trace_error: {:already_tracing, pid}`.
* `test/tele_scope/runtime/legacy_lock_test.exs` (3 tests): free name;
  holder exits during the wait; holder stays alive past the wait.

**Test hardening found by the validation.** The first load run exposed a
second, test-only problem that the lock wait made more likely.
`tracer_test.exs` "owner death stops tracing" waited the default 100 ms for
its owner to report a started tracer. A start that waits for a shutting-down
tracer can take longer. When that assertion failed, the test ended without
killing its owner, so a live tracer held the lock and 13 later tracer tests
were refused (14 failures in one run). The same pattern existed in
`handlers_test.exs` and `observer_test.exs`. All three now wait up to 5 s
and kill their spawned owner in `on_exit`, so a failed assertion cannot leak
VM-wide tracing state into later tests.

**Results.**
* Full suite (`--include peer --include integration --warnings-as-errors`):
  **2 doctests, 197 tests, 0 failures** on Elixir 1.15.8/26.1.2, 1.17.0/26.1.2,
  1.17.0/27.0, 1.19.7/28.5 and 1.20.1/29.0, and **199 passed** on
  1.20.5/29.1.3 (rerun).
* Full suite on 1.15.8/26.1.2 under CPU load (6 busy loops), after the test
  hardening: **6/6 passed**. Before: the flake; between the two fixes, 1 of
  4 runs failed with the cascade described above.
* **Separate, pre-existing, rare:** one full-suite run on 1.20.5/29.1.3
  failed `audit_regressions_test.exs` R2 (tracer burst). The gate closed,
  but the mailbox had already reached 82,244 messages (`status: :overload`,
  `gate_closures: 1`), above the 50,000 breaker limit and above the
  1-27k worst case stated in LIMITATIONS. The test passed 20 of 20 times
  alone, and in every other full run. It is unrelated to this fix (OTP 29
  uses trace sessions, no lock). Memory stayed bounded by the breaker
  (about 10 MB transiently). Recorded as a known issue; not fixed here.

**Release impact.** The `v0.1.0` tag (`8ebb800`) does not contain this
fix. The maintainer decided not to publish 0.1.0 to Hex and to release this
fix as **0.1.1**, the first version on Hex: `@version "0.1.1"`, CHANGELOG
`## v0.1.1 (2026-12-16)`, and v0.1.0 marked "tagged, not published on Hex".

---

## N. Published package validated from Hex (2026-12-16)

`tele_scope` **0.1.1** was published to Hex by the maintainer (inserted
2026-12-16T11:28:41Z), from tag `v0.1.1` (`110acbc`). The validation below
used the package exactly as users get it.

**Integrity.**
* hex.pm: version 0.1.1 (the only release, latest stable), licence MIT,
  one requirement `telemetry ~> 1.0`, not retired, docs published.
* The tarball downloaded from `repo.hex.pm` has SHA-256
  `a7fd67c8776187d460cfbcf1fc77bb510935c4c5cd3e8d39a40d394012a2a93b`,
  identical to the checksum hex.pm reports for 0.1.1.
* All 39 files in the package (`lib/`, `mix.exs`, `.formatter.exs`, `LICENSE`
  and the Markdown guides) are byte-identical to tag `v0.1.1`; the package
  contains no other files.

**Fresh Phoenix app installing from Hex** (`mix phx.new --database sqlite3`,
generator 1.8.16, Elixir 1.17.0 / OTP 26.1.2), with
`{:tele_scope, "~> 0.1", only: [:dev, :test], runtime: false}`: `mix
deps.get` resolved `tele_scope 0.1.1` from Hex, with `telemetry 1.4.3`.

| Check | Result |
|---|---|
| `mix telemetry.check --strict` (clean `_build`) | exit 0; 86 events from 927 modules (31 analysed); 0 errors, 0 warnings, 34 info |
| `mix telemetry.check --strict --format json --output check.json` | exit 0; valid JSON, `schema_version` 1, `generator` "tele_scope 0.1.1" |
| JSON on stdout after `mix deps.compile tele_scope` | valid JSON |
| `mix telemetry.check --runtime --serve --duration 20000 --strict`, 6 live HTTP requests (all 200) | exit 0; 0 errors, 0 warnings, 105 info; no limitations |
| `mix telemetry.explore --runtime --serve --duration 15000`, 5 live requests | observed `phoenix.endpoint.init` (1), `phoenix.endpoint.start` / `stop` (6 / 6), `phoenix.router_dispatch.stop` (6), `bandit.request.stop` (5), `ecto.repo.init` (1), `hex_app.repo.query` (12); 22 of 86 events observed |

**Docs.** https://tele-scope.hexdocs.pm/ serves the 0.1.1 documentation; its
"View source" links point to `blob/v0.1.1/...` on GitHub, so the tag link
(TS-L1) works.

**Status.** 0.1.1 is released and verified from Hex. Open, non-blocking
items: TS-L2, TS-L5, TS-L6, TS-L7, the rare R2 burst overshoot on OTP 29
(section M), and the GitHub Actions major-version upgrade (Node 20
deprecation warnings).
