defmodule TeleScope.Runtime.LegacyLockTest do
  use ExUnit.Case, async: true

  alias TeleScope.Runtime.LegacyLock

  defp name, do: :"legacy_lock_test_#{System.unique_integer([:positive])}"

  defp holder do
    spawn(fn -> receive do: (:release -> :ok) end)
  end

  test "registers when the name is free" do
    n = name()
    assert :ok = LegacyLock.register(self(), n, 0)
    assert Process.whereis(n) == self()
  end

  test "waits for a holder that exits during the wait, then registers" do
    n = name()
    h = holder()
    Process.register(h, n)
    Process.send_after(h, :release, 50)
    {us, result} = :timer.tc(fn -> LegacyLock.register(self(), n, 2_000) end)
    assert result == :ok
    assert Process.whereis(n) == self()
    assert us >= 40_000 and us < 2_000_000
  end

  test "gives up after the wait when the holder stays alive" do
    n = name()
    h = holder()
    Process.register(h, n)
    {us, result} = :timer.tc(fn -> LegacyLock.register(self(), n, 100) end)
    assert result == {:error, h}
    assert Process.whereis(n) == h
    assert us >= 90_000
    send(h, :release)
  end
end
