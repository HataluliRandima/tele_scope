defmodule TeleScope.RulesTest do
  use ExUnit.Case, async: false
  import TeleScope.Test.Fixtures
  alias TeleScope.Catalog

  test "Ecto rule: default prefix from repo module (behaviour) and configured prefix" do
    dir = tmp_dir("ecto")

    compile_elixir(
      """
      defmodule Ecto.Repo do
        @callback config() :: keyword()
      end
      defmodule RuleApp.Repo do
        @behaviour Ecto.Repo
        def config, do: []
      end
      defmodule RuleApp.ReadRepo do
        @behaviour Ecto.Repo
        def config, do: []
      end
      """,
      dir
    )

    env = %{
      rule_app: [
        ecto_repos: [RuleApp.Repo, RuleApp.ReadRepo],
        "Elixir.RuleApp.ReadRepo": [telemetry_prefix: [:rule_app, :replica]]
      ]
    }

    cat = catalog([{:rule_app, dir}], get_env: &Map.get(env, &1, []))
    assert %{sources: sources} = Catalog.get(cat, [:rule_app, :repo, :query])
    assert MapSet.member?(sources, :config_rule)
    assert Catalog.get(cat, [:rule_app, :replica, :query])
    refute Catalog.get(cat, [:rule_app, :read_repo, :query])
  end

  test "Plug.Telemetry rule: runtime and compile init modes" do
    dir = tmp_dir("plug")

    compile_elixir(
      """
      defmodule RuleApp.Endpoint do
        def runtime(conn), do: Plug.Telemetry.call(conn, Plug.Telemetry.init(event_prefix: [:rule_app, :endpoint]))
        def compile(conn), do: Plug.Telemetry.call(conn, {[:rule_app, :api, :start], [:rule_app, :api, :stop], []})
      end
      """,
      dir
    )

    cat = catalog([{:rule_app, dir}])

    for name <- [
          [:rule_app, :endpoint, :start],
          [:rule_app, :endpoint, :stop],
          [:rule_app, :api, :start],
          [:rule_app, :api, :stop]
        ] do
      e = Catalog.get(cat, name)
      assert e, "missing #{inspect(name)}"
      assert MapSet.member?(e.sources, :static_resolved)
    end
  end

  test "telemetry_registry-style declarations (persisted telemetry_event attributes)" do
    dir = tmp_dir("registry")

    compile_elixir(
      """
      defmodule RuleApp.Declared do
        Module.register_attribute(__MODULE__, :telemetry_event, accumulate: true, persist: true)
        @telemetry_event %{event: [:rule_app, :declared, :stop], description: "d", measurements: "m", metadata: "md"}
        @telemetry_event %{event: "not a list", description: "invalid declaration is ignored"}
        def noop, do: :ok
      end
      """,
      dir
    )

    cat = catalog([{:rule_app, dir}])
    e = Catalog.get(cat, [:rule_app, :declared, :stop])
    assert MapSet.member?(e.sources, :declared)
    assert TeleScope.Event.confidence(e) == :declared
    assert e.declaration.description == "d"
    assert map_size(cat.events) == 1
  end

  defmodule BrokenRule do
    @behaviour TeleScope.Discovery.Rule
    def config_events(_), do: raise("rule bug")
    def watched_calls, do: [{Kernel, :inspect, 1}]
    def on_call(_, _, _), do: raise("rule bug")
  end

  test "a failing third-party rule never breaks discovery" do
    dir = tmp_dir("broken")

    compile_elixir(
      "defmodule RuleApp.X do\n def a, do: inspect(:telemetry.execute([:x, :y], %{}, %{}))\nend",
      dir
    )

    cat = catalog([{:x, dir}], rules: [BrokenRule])
    assert Catalog.get(cat, [:x, :y])
    assert [%{rule: BrokenRule, error: "rule bug"}] = cat.config_errors
  end

  # TS-M1 (final release audit): only exceptions from on_call/3 were
  # isolated; a throw or exit killed the analyzer task, Task.async_stream
  # and the caller, and an exception was swallowed without a diagnostic.
  describe "call-site rules that fail" do
    defmodule RaisingCallRule do
      def watched_calls, do: [{RuleApp.Lib, :go, 1}]
      def on_call(_, _, _), do: raise("call rule bug")
    end

    defmodule ThrowingCallRule do
      def watched_calls, do: [{RuleApp.Lib, :go, 1}]
      def on_call(_, _, _), do: throw(:call_rule_bug)
    end

    defmodule ExitingCallRule do
      def watched_calls, do: [{RuleApp.Lib, :go, 1}]
      def on_call(_, _, _), do: exit(:call_rule_bug)
    end

    defmodule InvalidResultCallRule do
      def watched_calls, do: [{RuleApp.Lib, :go, 1}]
      def on_call(_, _, _), do: :not_a_list
    end

    # a healthy rule in the same scan (another call in the same module): its
    # results must survive the failing rule
    defmodule GoodCallRule do
      def watched_calls, do: [{RuleApp.Lib, :ok, 0}]
      def on_call(_, _, _), do: [{:execute, [[:rule_app, :from_good_rule]], %{}}]
    end

    # TS-L11: rules watching the *same* call as each other
    defmodule SameCallRuleA do
      def watched_calls, do: [{RuleApp.Lib, :go, 1}]
      def on_call(_, _, _), do: [{:execute, [[:rule_app, :from_rule_a]], %{}}]
    end

    defmodule SameCallRuleB do
      def watched_calls, do: [{RuleApp.Lib, :go, 1}, {RuleApp.Lib, :go, 1}]
      def on_call(_, _, _), do: [{:execute, [[:rule_app, :from_rule_b]], %{}}]
    end

    setup do
      dir = tmp_dir("failing_call_rules")

      compile_elixir(
        """
        defmodule RuleApp.Caller do
          def run, do: RuleApp.Lib.go(1)
          def fine, do: RuleApp.Lib.ok()
          def emit, do: :telemetry.execute([:rule_app, :same_module], %{}, %{})
        end
        defmodule RuleApp.Other do
          def emit, do: :telemetry.execute([:rule_app, :other_module], %{}, %{})
        end
        """,
        dir
      )

      %{dir: dir}
    end

    for {rule, error} <- [
          {RaisingCallRule, "call rule bug"},
          {ThrowingCallRule, "** (throw) :call_rule_bug"},
          {ExitingCallRule, "** (exit) :call_rule_bug"},
          {InvalidResultCallRule, "on_call/3 returned an invalid result: :not_a_list"}
        ] do
      @rule rule
      @error error

      test "#{inspect(rule)}: the scan completes, other results survive, TS012 names the rule",
           %{dir: dir} do
        # run in a separate, unlinked process: before the fix a throw or exit
        # took the scanning process down
        sup = start_supervised!(Task.Supervisor)

        task =
          Task.Supervisor.async_nolink(sup, fn ->
            catalog([{:rule_app, dir}], rules: [@rule, GoodCallRule])
          end)

        assert {:ok, cat} = Task.yield(task, 30_000)

        # the same module, another module and the healthy rule are unaffected
        assert Catalog.get(cat, [:rule_app, :same_module])
        assert Catalog.get(cat, [:rule_app, :other_module])
        assert Catalog.get(cat, [:rule_app, :from_good_rule])

        assert [%{reason: {:rule_failed, @rule, @error}, module: RuleApp.Caller}] =
                 Enum.filter(cat.static.errors, &match?({:rule_failed, _, _}, &1.reason))

        assert [diag] =
                 cat
                 |> TeleScope.Diagnostics.run()
                 |> Enum.filter(&(&1.code == "TS012"))

        assert diag.limitation and diag.severity == :info
        assert diag.message =~ "Discovery rule #{inspect(@rule)} failed"
        assert diag.message =~ "RuleApp.Caller"
        assert diag.message =~ @error
        assert diag.detail.rule == @rule

        # limitations never fail a check
        assert %{status: :passed} = TeleScope.Diagnostics.evaluate([diag], strict: true)
      end
    end

    # final release audit TS-L11: the rule index was %{mfa => rule}, so only
    # the last rule watching a call was ever called
    test "every rule watching the same call contributes its events", %{dir: dir} do
      cat = catalog([{:rule_app, dir}], rules: [SameCallRuleA, SameCallRuleB])

      assert %{sources: a} = Catalog.get(cat, [:rule_app, :from_rule_a])
      assert %{sources: b} = Catalog.get(cat, [:rule_app, :from_rule_b])
      assert MapSet.member?(a, :static_resolved) and MapSet.member?(b, :static_resolved)

      # a rule listing the same MFA twice is still called once per call site
      sites = for e <- [Catalog.get(cat, [:rule_app, :from_rule_b])], s <- e.call_sites, do: s
      assert [%{module: RuleApp.Caller, via: {:rule, SameCallRuleB}}] = sites
    end

    test "a failing rule does not stop another rule watching the same call", %{dir: dir} do
      for failing <- [ThrowingCallRule, ExitingCallRule, RaisingCallRule] do
        for rules <- [[failing, SameCallRuleA], [SameCallRuleA, failing]] do
          cat = catalog([{:rule_app, dir}], rules: rules)
          assert Catalog.get(cat, [:rule_app, :from_rule_a]), inspect(rules)

          assert [%{detail: %{rule: ^failing}}] =
                   cat
                   |> TeleScope.Diagnostics.run()
                   |> Enum.filter(&(&1.code == "TS012"))
        end
      end
    end
  end
end
