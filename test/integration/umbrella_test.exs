defmodule TeleScope.Integration.UmbrellaTest do
  @moduledoc """
  End-to-end tests of the mix tasks in an umbrella project (final release
  audit TS-L9: umbrella support had only been verified by hand).

  A throwaway umbrella with two children is generated: `core` emits events
  and boots an application that emits one more; `web` attaches a handler to
  a misspelled `core` event. TeleScope is a dependency of the umbrella root
  and the tasks run from the root, as a user would run them.

  Excluded by default (it compiles a project): `mix test --include integration`.
  Needs no network: `:telemetry` is copied from this project's `deps/`.
  """
  use ExUnit.Case, async: false
  @moduletag :integration
  @moduletag timeout: 300_000

  alias TeleScope.Test.JSONDecoder

  @root Path.expand("../..", __DIR__)

  @root_mix_exs """
  defmodule UmbrellaFixture.MixProject do
    use Mix.Project

    def project do
      [apps_path: "apps", version: "0.1.0", start_permanent: false, deps: deps()]
    end

    defp deps, do: [{:tele_scope, path: TELE_SCOPE_PATH}]
  end
  """

  @core_mix_exs """
  defmodule Core.MixProject do
    use Mix.Project

    def project do
      [
        app: :core,
        version: "0.1.0",
        elixir: "~> 1.15",
        build_path: "../../_build",
        config_path: "../../config/config.exs",
        deps_path: "../../deps",
        lockfile: "../../mix.lock",
        deps: [{:telemetry, "~> 1.0"}]
      ]
    end

    def application, do: [extra_applications: [:logger], mod: {Core.Application, []}]
  end
  """

  @core_lib """
  defmodule Core.Orders do
    def created(id), do: :telemetry.execute([:core, :orders, :created], %{count: 1}, %{id: id})
  end

  defmodule Core.Application do
    use Application

    def start(_type, _args) do
      :telemetry.execute([:core, :boot], %{count: 1}, %{})
      Supervisor.start_link([], strategy: :one_for_one, name: Core.Supervisor)
    end
  end
  """

  @web_mix_exs """
  defmodule Web.MixProject do
    use Mix.Project

    def project do
      [
        app: :web,
        version: "0.1.0",
        elixir: "~> 1.15",
        build_path: "../../_build",
        config_path: "../../config/config.exs",
        deps_path: "../../deps",
        lockfile: "../../mix.lock",
        deps: [{:core, in_umbrella: true}]
      ]
    end

    def application, do: [extra_applications: [:logger]]
  end
  """

  @web_lib """
  defmodule Web.Handlers do
    # typo: core emits [:core, :orders, :created]
    def attach,
      do: :telemetry.attach("web-typo", [:core, :order, :created], &__MODULE__.handle/4, nil)

    def handle(_event, _measurements, _metadata, _config), do: :ok
  end
  """

  setup_all do
    dir =
      Path.join([
        System.tmp_dir!(),
        "tele_scope_test",
        "umbrella_#{System.unique_integer([:positive])}"
      ])

    File.rm_rf!(dir)
    on_exit(fn -> File.rm_rf!(dir) end)

    write = fn path, content ->
      full = Path.join(dir, path)
      File.mkdir_p!(Path.dirname(full))
      File.write!(full, content)
    end

    write.("mix.exs", String.replace(@root_mix_exs, "TELE_SCOPE_PATH", inspect(@root)))
    write.("config/config.exs", "import Config\n")
    write.("apps/core/mix.exs", @core_mix_exs)
    write.("apps/core/lib/core.ex", @core_lib)
    write.("apps/web/mix.exs", @web_mix_exs)
    write.("apps/web/lib/web.ex", @web_lib)
    File.cp!(Path.join(@root, "mix.lock"), Path.join(dir, "mix.lock"))
    File.mkdir_p!(Path.join(dir, "deps"))
    File.cp_r!(Path.join([@root, "deps", "telemetry"]), Path.join([dir, "deps", "telemetry"]))

    {out, status} = mix(dir, ["compile"])
    assert status == 0, "umbrella fixture failed to compile:\n#{out}"
    # see CLITest.settle_deps/1: a path dependency is regenerated after
    # compilations; compile it last so the tasks below start clean
    assert {_, 0} = mix(dir, ["deps.compile", "tele_scope"])
    %{dir: dir}
  end

  defp mix(dir, args) do
    System.cmd(System.find_executable("mix"), args,
      cd: dir,
      env: [
        {"MIX_ENV", "dev"},
        {"MIX_BUILD_ROOT", nil},
        {"MIX_BUILD_PATH", nil},
        {"MIX_DEPS_PATH", nil},
        {"MIX_LOCKFILE", nil},
        {"MIX_EXS", nil}
      ]
    )
  end

  test "check from the umbrella root: the typo in a child app is a project warning", %{dir: dir} do
    {out, status} = mix(dir, ["telemetry.check"])
    assert status == 0, out
    assert out =~ "[WARNING] TS002 Consumer references an event nothing emits"
    assert out =~ "[:core, :order, :created]"
    assert out =~ "Did you mean [:core, :orders, :created]?"

    {out, status} = mix(dir, ["telemetry.check", "--strict"])
    assert status == 1, out
    assert out =~ "Result: FAILED"
  end

  test "check --format json --output from the umbrella root", %{dir: dir} do
    path = Path.join(dir, "check.json")
    {_out, 1} = mix(dir, ["telemetry.check", "--strict", "--format", "json", "--output", path])
    doc = JSONDecoder.decode!(File.read!(path))

    assert [ts002] =
             Enum.filter(doc["diagnostics"], &(&1["code"] == "TS002" and &1["fails_check"]))

    assert ts002["event"] == ["core", "order", "created"]
    # both children count as the project's own applications
    assert ts002["detail"]["project_consumer"] == true
    assert [_location] = ts002["locations"]
  end

  test "explore lists events of every child app", %{dir: dir} do
    path = Path.join(dir, "explore.json")
    {_out, 0} = mix(dir, ["telemetry.explore", "--format", "json", "--output", path])
    events = Map.new(JSONDecoder.decode!(File.read!(path))["events"], &{&1["id"], &1})

    assert events["core.orders.created"]["apps"] == ["core"]
    assert events["core.boot"]["status"] == "static_only"
    assert events["core.order.created"]["status"] == "referenced_only"
  end

  test "--runtime from the umbrella root starts the children and observes boot events",
       %{dir: dir} do
    path = Path.join(dir, "runtime.json")

    {_out, 0} =
      mix(dir, [
        "telemetry.explore",
        "--runtime",
        "--duration",
        "500",
        "--format",
        "json",
        "--output",
        path
      ])

    doc = JSONDecoder.decode!(File.read!(path))
    assert doc["runtime"] != nil
    boot = Enum.find(doc["events"], &(&1["id"] == "core.boot"))
    assert boot["status"] == "observed"
    assert boot["count"] == 1
  end
end
