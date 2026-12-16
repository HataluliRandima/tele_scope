defmodule TeleScope.Runtime.LegacyLock do
  @moduledoc false

  # On OTP 26 (legacy tracing) TeleScope's tracer and handler invocation
  # counting use VM-global state, so each is serialized with a registered
  # name. A holder that is shutting down (for example because the process
  # that owned its capture exited) releases the name asynchronously, a few
  # milliseconds later. Refusing a capture started in that window made it run
  # without the tracer or without invocation counts for no real reason
  # (CI flake in pipeline_test; reproduced in 19 of 20 attempts started
  # right after the previous owner was killed). So on contention the caller
  # waits, up to `wait` ms, for the current holder to exit before giving up.
  # A genuinely concurrent capture is still refused, after the wait.

  @default_wait 1_000

  @doc "Registers `pid` under `name`; `{:error, holder}` if held after `wait` ms."
  @spec register(pid(), atom(), non_neg_integer()) :: :ok | {:error, pid() | nil}
  def register(pid, name, wait \\ @default_wait) do
    attempt(pid, name, System.monotonic_time(:millisecond) + wait)
  end

  defp attempt(pid, name, deadline) do
    if try_register(pid, name) do
      :ok
    else
      case Process.whereis(name) do
        # released between the failed registration and this lookup
        nil -> if now() < deadline, do: attempt(pid, name, deadline), else: {:error, nil}
        holder -> await_release(pid, name, holder, deadline)
      end
    end
  end

  defp await_release(pid, name, holder, deadline) do
    ref = Process.monitor(holder)

    receive do
      {:DOWN, ^ref, :process, ^holder, _} -> attempt(pid, name, deadline)
    after
      max(deadline - now(), 0) ->
        Process.demonitor(ref, [:flush])
        {:error, holder}
    end
  end

  defp try_register(pid, name) do
    Process.register(pid, name)
    true
  rescue
    ArgumentError -> false
  end

  defp now, do: System.monotonic_time(:millisecond)
end
