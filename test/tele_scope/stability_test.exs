defmodule TeleScope.StabilityTest do
  @moduledoc """
  Contract test for the public interface defined in STABILITY.md (final
  release audit TS-L10).

  It fails when a covered function, struct field, callback or JSON key
  disappears, and when a top-level JSON key, event key, call-site key or
  diagnostic key is added without being documented in STABILITY.md. Change
  STABILITY.md (and, for removals, the version) together with the code.
  """
  use ExUnit.Case, async: false

  import TeleScope.Test.Fixtures
  alias TeleScope.Test.JSONDecoder

  @stability File.read!(Path.expand("../../STABILITY.md", __DIR__))

  @public_functions [
    {TeleScope, [scan: 1, capture: 2, start_capture: 2, stop_capture: 2, diagnose: 1]},
    {TeleScope, [recommend_metrics: 2, report: 2]},
    {TeleScope.Catalog, [events: 1, get: 2, summary: 1]},
    {TeleScope.Event, [status: 1, confidence: 1, emitter_known?: 1]},
    {TeleScope.EventName,
     [classify: 1, literal?: 1, matches?: 2, format: 1, dotted: 1, valid_name?: 1, span_split: 1]},
    {TeleScope.Diagnostics, [run: 1, evaluate: 2, counts: 1, definitions: 0, definition: 1]},
    {TeleScope.Metrics, [recommend: 2, to_code: 1]},
    {TeleScope.CaptureError, [exception: 1, message: 1]}
  ]

  @event_fields ~w(name span apps sources call_sites observed count count_estimated
                   first_seen_at last_seen_at measurements metadata handlers
                   static_handlers metrics)a
  @call_site_fields ~w(kind app module function file line patterns)a
  @diagnostic_keys ~w(code check severity limitation title event message suggestion
                      locations detail)

  @check_json_keys ~w(schema_version generator environment status strict exit_code counts
                      summary runtime_captured diagnostics)
  @explore_json_keys ~w(schema_version generator environment filter summary static runtime
                        events patterns spans diagnostics metric_suggestions)
  @json_event_keys ~w(id name status confidence sources apps span call_sites rule_reasons
                      observed count count_estimated first_seen_at last_seen_at measurements
                      metadata processes handlers static_handlers metrics declaration)
  @json_call_site_keys ~w(kind app module function file line via)
  @json_pattern_keys ~w(pattern classification matched call_sites)
  @json_span_keys ~w(prefix start stop exception)

  setup_all do
    dir = tmp_dir("stability")

    compile_elixir(
      """
      defmodule Stab.App do
        def ok, do: :telemetry.execute([:stab, :ok], %{count: 1}, %{id: 1})
        def dyn(x), do: :telemetry.execute([:stab, x], %{}, %{})
        def job, do: :telemetry.span([:stab, :job], %{}, fn -> {:ok, %{}} end)
        def typo, do: :telemetry.attach("stab-typo", [:stab, :okk], &__MODULE__.h/4, nil)
        def h(_, _, _, _), do: :ok
      end
      """,
      dir
    )

    catalog = catalog([{:stab, dir}])
    diagnostics = TeleScope.diagnose(catalog)
    assert diagnostics != [], "the fixture must produce diagnostics"
    %{catalog: catalog, diagnostics: diagnostics}
  end

  defp documented!(keys) do
    for key <- keys do
      assert @stability =~ "`#{key}`",
             "`#{key}` is pinned here but not documented in STABILITY.md"
    end
  end

  test "covered functions exist" do
    for {mod, funs} <- @public_functions, {fun, arity} <- funs do
      Code.ensure_loaded!(mod)
      assert function_exported?(mod, fun, arity), "#{inspect(mod)}.#{fun}/#{arity} is covered"
      assert @stability =~ "#{fun}/#{arity}", "#{fun}/#{arity} missing from STABILITY.md"
    end
  end

  test "covered struct fields exist and are documented" do
    assert MapSet.subset?(MapSet.new(@event_fields), MapSet.new(Map.keys(%TeleScope.Event{})))

    assert MapSet.subset?(
             MapSet.new(@call_site_fields),
             MapSet.new(Map.keys(%TeleScope.Discovery.CallSite{}))
           )

    documented!(@event_fields)
    documented!(@call_site_fields)
  end

  test "the discovery rule behaviour keeps its callbacks" do
    callbacks = TeleScope.Discovery.Rule.behaviour_info(:callbacks)

    for cb <- [watched_calls: 0, on_call: 3, config_events: 1] do
      assert cb in callbacks
    end

    documented!(~w(watched_calls/0 on_call/3 config_events/1))
    documented!(~w(module app eval_name literal apps get_env implementations))
  end

  test "diagnostic maps have exactly the documented keys", %{diagnostics: diagnostics} do
    for d <- diagnostics do
      assert Enum.sort(Enum.map(Map.keys(d), &to_string/1)) == Enum.sort(@diagnostic_keys)
    end

    documented!(@diagnostic_keys)
  end

  test "mix telemetry.check JSON document (schema version 1)",
       %{catalog: catalog, diagnostics: diagnostics} do
    verdict = TeleScope.Diagnostics.evaluate(diagnostics, strict: true)
    json = TeleScope.Reporters.JSON.render_check(catalog, diagnostics, verdict)
    doc = JSONDecoder.decode!(json)

    assert doc["schema_version"] == 1
    assert Enum.sort(Map.keys(doc)) == Enum.sort(@check_json_keys)
    assert Enum.sort(Map.keys(doc["counts"])) == ~w(error info warning)
    assert Enum.sort(Map.keys(doc["environment"])) == ~w(elixir otp_release telemetry)

    for d <- doc["diagnostics"] do
      assert Enum.sort(Map.keys(d)) == Enum.sort(["fails_check" | @diagnostic_keys])
    end

    documented!(@check_json_keys ++ ~w(fails_check otp_release elixir telemetry))
  end

  test "mix telemetry.explore JSON document (schema version 1)", %{catalog: catalog} do
    doc = JSONDecoder.decode!(TeleScope.report(catalog, format: :json))

    assert doc["schema_version"] == 1
    assert Enum.sort(Map.keys(doc)) == Enum.sort(@explore_json_keys)
    assert Map.keys(doc["filter"]) == ["apps"]

    for e <- doc["events"] do
      assert Enum.sort(Map.keys(e)) == Enum.sort(@json_event_keys)

      for s <- e["call_sites"],
          do: assert(Enum.sort(Map.keys(s)) == Enum.sort(@json_call_site_keys))
    end

    assert doc["patterns"] != [] and doc["spans"] != []
    for p <- doc["patterns"], do: assert(Enum.sort(Map.keys(p)) == Enum.sort(@json_pattern_keys))
    for s <- doc["spans"], do: assert(Enum.sort(Map.keys(s)) == Enum.sort(@json_span_keys))

    documented!(
      @explore_json_keys ++
        @json_event_keys ++ @json_call_site_keys ++ @json_pattern_keys ++ @json_span_keys
    )
  end
end
