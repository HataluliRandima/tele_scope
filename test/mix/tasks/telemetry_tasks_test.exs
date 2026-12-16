defmodule Mix.Tasks.TelemetryTasksTest do
  @moduledoc """
  In-process tests of the mix tasks' argument handling. Invalid usage must
  exit with status 2 *before* compiling or scanning anything. End-to-end
  runs against a generated project are in test/integration/cli_test.exs.
  """
  use ExUnit.Case, async: false

  setup do
    previous = Mix.shell()
    Mix.shell(Mix.Shell.Process)
    on_exit(fn -> Mix.shell(previous) end)
  end

  defp usage_error(task, argv) do
    assert catch_exit(task.run(argv)) == {:shutdown, 2}
    assert_received {:mix_shell, :error, [message]}
    message
  end

  for task <- [Mix.Tasks.Telemetry.Check, Mix.Tasks.Telemetry.Explore] do
    @task task
    @name task |> Module.split() |> Enum.drop(2) |> Enum.map_join(".", &String.downcase/1)

    describe "mix #{@name}" do
      test "unknown option" do
        msg = usage_error(@task, ["--bogus"])
        assert msg =~ "#{@name}: unknown option --bogus"
        assert msg =~ "mix help #{@name}"
      end

      test "invalid option value" do
        assert usage_error(@task, ["--duration", "soon"]) =~
                 ~s(invalid value "soon" for --duration)
      end

      test "non-positive duration" do
        assert usage_error(@task, ["--runtime", "--duration", "0"]) =~
                 "--duration must be a positive number of milliseconds"
      end

      test "unknown format" do
        assert usage_error(@task, ["--format", "xml"]) =~
                 "unknown --format xml (expected console or json)"
      end

      test "unexpected positional argument" do
        assert usage_error(@task, ["my_app"]) =~ ~s(unexpected argument "my_app")
      end
    end
  end

  # final release audit TS-L8: OTP 24/25 were installable but never tested
  describe "Erlang/OTP version check" do
    test "releases below 26 are refused with exit status 2 and a clear message" do
      for release <- ["24", "25"] do
        assert catch_exit(TeleScope.Mix.Helpers.check_otp!("telemetry.check", release)) ==
                 {:shutdown, 2}

        assert_received {:mix_shell, :error, [message]}

        assert message ==
                 "telemetry.check: TeleScope requires Erlang/OTP 26 or later; this VM runs OTP #{release}"
      end
    end

    test "supported releases pass, including the running VM" do
      for release <- ["26", "27", "28", "29", System.otp_release()],
          do: assert(TeleScope.Mix.Helpers.check_otp!("telemetry.check", release) == :ok)

      refute_received {:mix_shell, :error, _}
    end

    test "runtime capture uses the same minimum and explains a refusal" do
      assert TeleScope.Runtime.Capture.min_otp() == 26
      refute TeleScope.Runtime.Capture.otp_supported?("25")
      refute TeleScope.Runtime.Capture.otp_supported?("not a release")
      assert TeleScope.Runtime.Capture.otp_supported?("26")
      assert TeleScope.Runtime.Capture.otp_supported?()

      assert TeleScope.CaptureError.message(%TeleScope.CaptureError{
               reason: {:unsupported_otp, "25", 26}
             }) ==
               "runtime capture failed: TeleScope requires Erlang/OTP 26 or later for runtime capture; this VM runs OTP 25"
    end
  end

  test "both tasks document their exit status" do
    for task <- [Mix.Tasks.Telemetry.Check, Mix.Tasks.Telemetry.Explore] do
      {:docs_v1, _, _, _, %{"en" => doc}, _, _} = Code.fetch_docs(task)
      assert doc =~ "## Exit status"
      assert doc =~ "`2` - invalid usage"
    end
  end
end
