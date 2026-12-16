# Stability and versioning

TeleScope follows [Semantic Versioning](https://semver.org). This page
defines what is covered by it: the **public interface**. Everything else is
internal and can change in any release.

Before 1.0, breaking changes to the public interface happen only in a
**minor** release (0.1 -> 0.2) and are listed in the CHANGELOG. Patch
releases (0.1.0 -> 0.1.1) never break it. From 1.0 on, breaking changes
require a major release.

"Breaking" means removing or renaming something listed here, changing its
type or meaning, or making previously valid input invalid. Adding options,
functions, diagnostic codes, JSON keys or struct fields is not breaking.
Fixing a false positive or a false negative in a diagnostic is a bug fix,
not a breaking change, even if a `--strict` check that used to fail now
passes (or the reverse).

## 1. Command line

* Task names `mix telemetry.explore` and `mix telemetry.check`.
* Their documented options (`mix help telemetry.check`,
  `mix help telemetry.explore`) and the meaning of `--strict`.
* Exit statuses: `0` passed, `1` failing diagnostics, `2` TeleScope could
  not run (invalid usage, unsupported Erlang/OTP, or `--runtime` could not
  run).
* `--format json` produces the documents in section 4.

Not covered: the human-readable console output (wording, layout, colours).
Parse the JSON documents instead.

## 2. Diagnostics

* Codes `TS001`-`TS013` and their check atoms
  (`TeleScope.Diagnostics.definitions/0`). A code is never renumbered or
  reused for another meaning.
* The severities a code can have (`definition.severities`), and the rule
  that limitations (`limitation: true`) are always `:info` and never fail a
  check.
* The keys of a diagnostic map: `code`, `check`, `severity`, `limitation`,
  `title`, `event`, `message`, `suggestion`, `locations`, `detail`.

Not covered: the text of `title`, `message` and `suggestion`, and the
contents of `detail` (check-specific; keys may be added, renamed or
removed).

## 3. Elixir API

| Module | Covered |
|---|---|
| `TeleScope` | `scan/1`, `capture/2`, `start_capture/2`, `stop_capture/2`, `diagnose/1`, `recommend_metrics/2`, `report/2`, and the options they document |
| `TeleScope.Catalog` | the struct as an opaque value, `events/1`, `get/2`, `summary/1` |
| `TeleScope.Event` | the fields `name`, `span`, `apps`, `sources`, `call_sites`, `observed`, `count`, `count_estimated`, `first_seen_at`, `last_seen_at`, `measurements`, `metadata`, `handlers`, `static_handlers`, `metrics` (read-only), and `status/1`, `confidence/1`, `emitter_known?/1` |
| `TeleScope.EventName` | `classify/1`, `literal?/1`, `matches?/2`, `format/1`, `dotted/1`, `valid_name?/1`, `span_split/1`, and the pattern representation |
| `TeleScope.Discovery.CallSite` | the fields `kind`, `app`, `module`, `function`, `file`, `line`, `patterns` (read-only), as found in `Event.call_sites` |
| `TeleScope.Diagnostics` | `run/1`, `evaluate/2`, `counts/1`, `definitions/0`, `definition/1` |
| `TeleScope.Metrics` | `recommend/2`, `to_code/1` (the generated code text is not covered) |
| `TeleScope.CaptureError` | the exception (`exception/1`, `message/1`) and its `reason` field (the message text is not covered) |

Capture options covered by `capture/2` and `start_capture/2`: `:duration`,
`:trace`, `:track_handlers`, `observer: [:sample_rate, :max_events]` and
`tracer: [:max_names, :max_mailbox, :allow_long]`. Other tuning options of
the runtime components are internal.

## 4. JSON documents (schema version 1)

Both documents carry `"schema_version": 1`. Within version 1, keys are only
added. Removing or renaming a key listed below, or changing its type,
requires schema version 2 (and a breaking release). Values that are maps of
statistics or check-specific data (`detail`, `runtime`, `static`,
`summary` counters) may gain or lose keys inside them.

`mix telemetry.check --format json`:

| Key | Type |
|---|---|
| `schema_version` | integer |
| `generator` | string |
| `environment` | object: `otp_release`, `elixir`, `telemetry` |
| `status` | `"passed"` or `"failed"` |
| `strict` | boolean |
| `exit_code` | `0` or `1` |
| `counts` | object: `error`, `warning`, `info` (integers) |
| `summary` | object |
| `runtime_captured` | boolean |
| `diagnostics` | array of diagnostic objects (keys of section 2, plus `fails_check`) |

`mix telemetry.explore --format json` (and `TeleScope.report(catalog, format: :json)`):

| Key | Type |
|---|---|
| `schema_version`, `generator`, `environment` | as above |
| `filter` | object: `apps` |
| `summary` | object |
| `static` | object or `null` |
| `runtime` | object or `null` |
| `events` | array of event objects |
| `patterns` | array of objects: `pattern`, `classification`, `matched`, `call_sites` |
| `spans` | array of objects: `prefix`, `start`, `stop`, `exception` |
| `diagnostics` | array of diagnostic objects |
| `metric_suggestions` | array or `null` |

Event objects: `id` (dotted name), `name` (array of strings), `status`,
`confidence`, `sources`, `apps`, `span`, `call_sites`, `rule_reasons`,
`observed`, `count`, `count_estimated`, `first_seen_at`, `last_seen_at`,
`measurements`, `metadata`, `processes`, `handlers`, `static_handlers`,
`metrics`, `declaration`.

Call-site objects: `kind`, `app`, `module`, `function`, `file`, `line`, `via`.

A contract test (`test/tele_scope/stability_test.exs`) fails when a listed
key or function disappears, and when a new top-level JSON key, event key or
diagnostic key is added without being listed here.

## 5. Extension point: discovery rules

The `TeleScope.Discovery.Rule` behaviour is covered: its callbacks
(`watched_calls/0`, `on_call/3`, `config_events/1`), the shape of their
results, and the keys of the contexts they receive (`module`, `app`,
`eval_name`, `literal` for `on_call/3`; `apps`, `get_env`, `implementations`
for `config_events/1`). The module names of the shipped rules
(`TeleScope.Discovery.Rules.Ecto`, `TeleScope.Discovery.Rules.PlugTelemetry`)
are covered, so they can be listed in the `:rules` option. The list returned
by `default_rules/0` may grow.

One caveat is outside TeleScope's control: `on_call/3` receives argument
expressions in the **Erlang abstract format of the running OTP release**.
If a future OTP release changes that format, rules that inspect it may need
changes. Prefer the `eval_name` and `literal` helpers to matching abstract
forms directly.

## 6. Internal (not covered)

* `TeleScope.Discovery.Scanner`, `Analyzer`, `Eval` and `Beam`.
* `TeleScope.Runtime.*` (`Capture`, `Tracer`, `Observer`, `Handlers`,
  `Shape`): use `TeleScope.capture/2` and `start_capture/2`.
* `TeleScope.Reporters.*`: use `TeleScope.report/2` and the JSON documents.
* Functions of the modules in section 3 that are not listed there (for
  example `Catalog.add_static/2`), and every module or function marked
  `@moduledoc false` or `@doc false`.
* The runtime footprint: overhead, memory, default limits and the tracing
  mechanism can change in any release to make TeleScope safer or cheaper.
