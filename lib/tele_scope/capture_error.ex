defmodule TeleScope.CaptureError do
  @moduledoc """
  Raised by `TeleScope.capture/2` and `TeleScope.stop_capture/2` when a
  runtime capture cannot be started or is no longer running.

  `reason` is the underlying error term; `message/1` explains it.

  **Stability:** public API, covered by Semantic Versioning; see the
  [Stability guide](STABILITY.md). The message text is not covered.
  """
  defexception [:reason]

  @impl true
  def message(%{reason: reason}), do: "runtime capture failed: " <> describe(reason)

  @doc false
  def describe({:invalid_option, {:duration, value}}),
    do: "invalid :duration #{inspect(value)}; expected a positive integer (milliseconds)"

  def describe({:duration_too_long, duration, max}),
    do:
      "invalid :duration #{duration}: the tracer allows at most #{max} ms " <>
        "(#{format_minutes(max)}). Use a shorter duration, capture without tracing " <>
        "(trace: false, or --no-trace for the mix tasks), or pass tracer: [allow_long: true] from code"

  def describe({:unsupported_otp, release, min}),
    do:
      "TeleScope requires Erlang/OTP #{min} or later for runtime capture; this VM runs OTP #{release}"

  def describe({:invalid_option, {key, value}}),
    do: "invalid option #{inspect(key)}: #{inspect(value)}"

  def describe({:observer_failed, {%{__exception__: true} = e, _stack}}),
    do: "the observer could not start: " <> Exception.message(e)

  def describe({:observer_failed, reason}),
    do: "the observer could not start: #{inspect(reason)}"

  def describe(:not_running),
    do:
      "the capture is not running (it was already stopped, or the process that started it exited)"

  def describe(reason), do: inspect(reason)

  defp format_minutes(ms) when rem(ms, 60_000) == 0, do: "#{div(ms, 60_000)} minutes"
  defp format_minutes(ms), do: "#{Float.round(ms / 60_000, 1)} minutes"
end
