defmodule TeleScope.Integration.CLITest do
  @moduledoc """
  End-to-end tests of `mix telemetry.check` and `mix telemetry.explore`:
  a throwaway Mix project that depends on TeleScope by path is generated
  and the real `mix` executable is run against it. This verifies exit
  codes, strict mode, and that JSON written to stdout is parseable even
  when the project is recompiled first.

  Excluded by default (it compiles a project, ~10-30 s):

      mix test --include integration

  Needs no network: `:telemetry` is copied from this project's `deps/`.
  """
  use ExUnit.Case, async: false
  @moduletag :integration
  @moduletag timeout: 300_000

  alias TeleScope.Test.JSONDecoder

  @root Path.expand("../..", __DIR__)

  @mix_exs """
  defmodule CliFixture.MixProject do
    use Mix.Project

    def project do
      [app: :cli_fixture, version: "0.1.0", elixir: "~> 1.15", deps: deps()]
    end

    def application, do: [extra_applications: [:logger]]

    defp deps, do: [{:tele_scope, path: TELE_SCOPE_PATH}]
  end
  """

  @lib """
  defmodule CliFixture do
    # emitted: [:cli_fixture, :order, :created]
    def order_created(id),
      do: :telemetry.execute([:cli_fixture, :order, :created], %{count: 1}, %{id: id})

    # typo: nothing emits [:cli_fixture, :ordr, :created] -> TS002 warning
    def attach,
      do: :telemetry.attach("cli-fixture-typo", [:cli_fixture, :ordr, :created], &__MODULE__.handle/4, nil)

    def handle(_event, _measurements, _metadata, _config), do: :ok
  end
  """

  setup_all do
    dir = create_fixture("cli")
    on_exit(fn -> File.rm_rf!(dir) end)

    {out, status} = mix(dir, ["compile"])
    assert status == 0, "fixture project failed to compile:\n#{out}"
    settle_deps(dir)
    %{dir: dir}
  end

  defp create_fixture(name, mix_exs \\ @mix_exs, lib \\ @lib) do
    dir =
      Path.join([
        System.tmp_dir!(),
        "tele_scope_test",
        "#{name}_#{System.unique_integer([:positive])}"
      ])

    File.rm_rf!(dir)
    File.mkdir_p!(Path.join(dir, "lib"))
    File.mkdir_p!(Path.join(dir, "deps"))

    File.write!(
      Path.join(dir, "mix.exs"),
      String.replace(mix_exs, "TELE_SCOPE_PATH", inspect(@root))
    )

    File.write!(Path.join([dir, "lib", "cli_fixture.ex"]), lib)
    File.cp!(Path.join(@root, "mix.lock"), Path.join(dir, "mix.lock"))
    File.cp_r!(Path.join([@root, "deps", "telemetry"]), Path.join([dir, "deps", "telemetry"]))
    dir
  end

  # Brings the fixture's dependencies up to date *before* a task whose stdout
  # must be pure JSON (final release audit TS-M5).
  #
  # TeleScope is a *path* dependency here. Mix makes path dependencies
  # inherit the parent project's config files, which include the parent's
  # `_build/dev/.mix/compile.lock`. Every compilation of the fixture moves
  # that file's mtime, so the next Mix invocation regenerates tele_scope's
  # .app file and prints "==> tele_scope / Generated tele_scope app" to
  # stdout *before* the task runs, where TeleScope cannot silence it. Which
  # test ran first decided whether that output landed in a JSON assertion,
  # which made these tests depend on the seed. Compiling the dependency here
  # does not touch the parent's compile.lock. Output before the task starts
  # on a cold build is covered (and documented) by the cold-build test.
  defp settle_deps(dir) do
    {out, status} = mix(dir, ["deps.compile", "tele_scope"])
    assert status == 0, "deps.compile failed:\n#{out}"
  end

  # stderr is kept separate: stdout must contain nothing but the report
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

  defp touch_source(dir) do
    # forces the next task to recompile the project inside TeleScope's
    # quiet shell
    File.write!(Path.join([dir, "lib", "cli_fixture.ex"]), "\n# #{System.unique_integer()}\n", [
      :append
    ])
  end

  test "check passes by default and reports the warning with its code", %{dir: dir} do
    {out, status} = mix(dir, ["telemetry.check"])
    assert status == 0, out
    assert out =~ "[WARNING] TS002 Consumer references an event nothing emits"
    assert out =~ "Suggestion: Did you mean [:cli_fixture, :order, :created]?"
    assert out =~ "Result: PASSED"
  end

  test "--strict fails with exit status 1", %{dir: dir} do
    {out, status} = mix(dir, ["telemetry.check", "--strict"])
    assert status == 1, out
    assert out =~ "(fails check)"
    assert out =~ "Result: FAILED (strict: errors and warnings fail)"
  end

  test "--format json on stdout stays parseable when the project recompiles", %{dir: dir} do
    settle_deps(dir)
    touch_source(dir)
    {out, status} = mix(dir, ["telemetry.check", "--strict", "--format", "json"])
    assert status == 1
    doc = JSONDecoder.decode!(out)
    assert %{"status" => "failed", "exit_code" => 1, "strict" => true} = doc
    assert Enum.any?(doc["diagnostics"], &(&1["code"] == "TS002" and &1["fails_check"]))
  end

  test "--output writes the JSON document to a file", %{dir: dir} do
    path = Path.join(dir, "check.json")
    {_out, status} = mix(dir, ["telemetry.check", "--format", "json", "--output", path])
    assert status == 0
    assert %{"status" => "passed", "exit_code" => 0} = JSONDecoder.decode!(File.read!(path))
  end

  test "explore --format json lists the project's events", %{dir: dir} do
    settle_deps(dir)
    touch_source(dir)
    {out, status} = mix(dir, ["telemetry.explore", "--format", "json", "--app", "cli_fixture"])
    assert status == 0
    doc = JSONDecoder.decode!(out)
    ids = Enum.map(doc["events"], & &1["id"])
    assert "cli_fixture.order.created" in ids
    assert "cli_fixture.ordr.created" in ids
  end

  test "--runtime capture in a real VM", %{dir: dir} do
    path = Path.join(dir, "runtime.json")

    {_out, status} =
      mix(dir, [
        "telemetry.check",
        "--runtime",
        "--duration",
        "300",
        "--format",
        "json",
        "--output",
        path
      ])

    assert status == 0
    doc = JSONDecoder.decode!(File.read!(path))
    assert doc["runtime_captured"] == true
  end

  # final release audit TS-M6: on a cold build Mix compiles the dependencies,
  # TeleScope included, and prints their output to stdout before the task
  # runs. --output must still produce a valid document; the README documents
  # that stdout is only guaranteed clean once dependencies are compiled.
  test "cold build: dependency compile output precedes the task, --output stays valid JSON" do
    dir = create_fixture("cli_cold")
    on_exit(fn -> File.rm_rf!(dir) end)
    path = Path.join(dir, "check.json")

    {out, status} =
      mix(dir, ["telemetry.check", "--strict", "--format", "json", "--output", path])

    # precondition: this really was a cold build (TeleScope itself was compiled)
    assert out =~ "==> tele_scope", out
    assert out =~ "Generated tele_scope app", out

    assert status == 1, out
    doc = JSONDecoder.decode!(File.read!(path))
    assert %{"status" => "failed", "exit_code" => 1, "strict" => true} = doc
    assert Enum.any?(doc["diagnostics"], &(&1["code"] == "TS002" and &1["fails_check"]))

    # once dependencies are compiled, stdout carries only the document
    settle_deps(dir)
    {out, 1} = mix(dir, ["telemetry.check", "--strict", "--format", "json"])
    assert %{"status" => "failed"} = JSONDecoder.decode!(out)
  end

  # final release audit TS-L4: an application that fails to boot under
  # --runtime made the task exit 1, the status reserved for failing
  # diagnostics
  test "--runtime: an application that fails to start exits with status 2" do
    mix_exs =
      String.replace(
        @mix_exs,
        "def application, do: [extra_applications: [:logger]]",
        "def application, do: [extra_applications: [:logger], mod: {CliFixture.App, []}]"
      )

    lib =
      @lib <>
        """
        defmodule CliFixture.App do
          use Application
          def start(_type, _args), do: raise("boom at boot")
        end
        """

    dir = create_fixture("cli_boot", mix_exs, lib)
    on_exit(fn -> File.rm_rf!(dir) end)
    assert {_, 0} = mix(dir, ["compile"])

    {out, status} =
      System.cmd(
        System.find_executable("mix"),
        ["telemetry.check", "--runtime", "--duration", "300"],
        cd: dir,
        stderr_to_stdout: true,
        env: [{"MIX_ENV", "dev"}, {"MIX_BUILD_ROOT", nil}, {"MIX_BUILD_PATH", nil}]
      )

    assert status == 2, out
    assert out =~ "telemetry.check: the application could not be started for the runtime capture"
    assert out =~ "boom at boot"
    refute out =~ "Result:"
  end

  test "invalid usage exits with status 2", %{dir: dir} do
    assert {_out, 2} = mix(dir, ["telemetry.check", "--format", "xml"])
    assert {_out, 2} = mix(dir, ["telemetry.explore", "--nope"])
  end
end
