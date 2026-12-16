defmodule TeleScope.Runtime.Handlers do
  @moduledoc """
  Runtime handler inspection.

  `:telemetry.list_handlers([])` enumerates **all** handlers (verified on
  telemetry 1.x: the empty prefix matches every event; `attach_many/4`
  handlers appear once per event).

  Invocation tracking uses `call_count` tracing on each handler's underlying
  function. Call counting needs no tracer process and sends no messages.
  Anonymous handlers are resolved to their compiled local function
  (`-fun-N-` with arity = fun arity + captured variables).

  Caveat: counts are per *function*. If several handler ids share one
  function (common with `attach_many/4` or reporters reusing a callback),
  the count is shared too; `per_handler_exact?` is false in that case.

  Handler `config` terms are never copied into results (they may contain
  credentials); only their type is reported.

  **Stability:** internal, not covered by Semantic Versioning; it can change
  in any release (see the [Stability guide](STABILITY.md)).
  """

  @compile {:no_warn_undefined, :trace}

  # OTP 26: call_count patterns are VM-global, so invocation tracking is
  # exclusive. The tracker's janitor holds this registered name.
  @legacy_lock TeleScope.Runtime.Handlers.LegacyLock

  alias TeleScope.Runtime.Shape

  @doc "All handlers except TeleScope's own, normalized."
  def list do
    :telemetry.list_handlers([])
    |> Enum.reject(&own?/1)
    |> Enum.map(fn h ->
      %{
        id: h.id,
        event_name: h.event_name,
        function: describe_fun(h.function),
        config_type: Shape.type(h.config)
      }
    end)
  end

  @doc "Handlers grouped by event name."
  def by_event(handlers \\ list()), do: Enum.group_by(handlers, & &1.event_name)

  defp own?(%{id: {TeleScope.Runtime.Observer, _}}), do: true
  defp own?(%{id: {{TeleScope.Runtime.Observer, _}, _}}), do: true
  defp own?(_), do: false

  @doc false
  def describe_fun(fun) when is_function(fun) do
    info = Function.info(fun)

    mfa =
      case info[:type] do
        :external -> {info[:module], info[:name], info[:arity]}
        :local -> {info[:module], info[:name], info[:arity] + length(info[:env] || [])}
      end

    %{type: info[:type], module: info[:module], name: info[:name], mfa: mfa}
  end

  def describe_fun(_), do: %{type: :unknown, module: nil, name: nil, mfa: nil}

  ## invocation tracking -------------------------------------------------------

  @doc """
  Starts `call_count` tracing for the handler functions. Returns a tracker
  that must be passed to `invocation_counts/1` and `stop_tracking/1`.

  Uses an isolated trace session on OTP 27+, global call_count on OTP 26.

  On OTP 26 only one tracker can count at a time: `call_count` patterns are
  VM-global, so a second tracker would reset the first one's counters and
  remove them when it stops (final release audit TS-M2). A tracker started
  while another one is active is returned *unavailable*:
  `tracker.unavailable` is `{:already_tracking, pid}`, it never touches the
  patterns, and `invocation_counts/1` returns `%{}` for it (counts unknown,
  never 0). For an active tracker `tracker.unavailable` is `nil`.
  """
  def track(handlers) do
    backend = TeleScope.Runtime.Tracer.capabilities().default_backend
    tracker = %{backend: backend, session: nil, mfas: [], tracked_at: %{}, janitor: nil}

    case backend do
      :session ->
        session = :trace.session_create(:tele_scope_handlers, self(), [])
        track_more(%{tracker | session: session} |> Map.put(:unavailable, nil), handlers)

      :legacy ->
        case start_legacy_janitor(self()) do
          {:ok, janitor} ->
            track_more(%{tracker | janitor: janitor} |> Map.put(:unavailable, nil), handlers)

          {:error, reason} ->
            Map.put(tracker, :unavailable, reason)
        end
    end
  end

  # OTP 26 call_count patterns are VM-global and survive the owner; the
  # janitor removes them if the owner is killed, and holds the exclusive
  # lock for as long as the tracker exists. (Sessions are destroyed
  # automatically with their owner.)
  defp start_legacy_janitor(owner) do
    janitor = spawn(fn -> legacy_janitor(Process.monitor(owner), []) end)

    # waits briefly for a tracker that is shutting down
    # (TeleScope.Runtime.LegacyLock)
    case TeleScope.Runtime.LegacyLock.register(janitor, @legacy_lock) do
      :ok ->
        {:ok, janitor}

      {:error, holder} ->
        Process.exit(janitor, :kill)
        {:error, {:already_tracking, holder}}
    end
  end

  defp legacy_janitor(ref, mfas) do
    receive do
      {:mfas, more} ->
        legacy_janitor(ref, more ++ mfas)

      :done ->
        :ok

      {:DOWN, ^ref, :process, _, _} ->
        for mfa <- mfas, do: :erlang.trace_pattern(mfa, false, [:local, :call_count])
        :ok
    end
  end

  @doc """
  Adds call counting for handlers attached after tracking started (e.g. when
  the capture begins before the application boots). Counts for such handlers
  start when they are first seen.
  """
  def track_more(%{unavailable: reason} = tracker, _handlers) when reason != nil, do: tracker

  def track_more(tracker, handlers) do
    new =
      handlers
      |> Enum.map(& &1.function.mfa)
      |> Enum.reject(&(is_nil(&1) or &1 in tracker.mfas))
      |> Enum.uniq()

    traced =
      Enum.filter(new, fn mfa ->
        n =
          case tracker.backend do
            :session -> :trace.function(tracker.session, mfa, true, [:local, :call_count])
            :legacy -> :erlang.trace_pattern(mfa, true, [:local, :call_count])
          end

        n > 0
      end)

    now = System.system_time(:millisecond)
    if tracker[:janitor] && traced != [], do: send(tracker.janitor, {:mfas, traced})

    %{
      tracker
      | mfas: tracker.mfas ++ traced,
        tracked_at: Map.merge(tracker.tracked_at, Map.new(traced, &{&1, now}))
    }
  end

  @doc "Handler ids sharing one function: `%{mfa => [id]}`."
  def shared_functions(handlers) do
    handlers
    |> Enum.group_by(& &1.function.mfa, & &1.id)
    |> Enum.map(fn {mfa, ids} -> {mfa, Enum.uniq(ids)} end)
    |> Enum.filter(fn {mfa, ids} -> mfa != nil and length(ids) > 1 end)
    |> Map.new()
  end

  @doc "Current invocation counts: `%{mfa => count}`."
  def invocation_counts(%{backend: backend, session: session, mfas: mfas}) do
    Map.new(mfas, fn mfa ->
      res =
        case backend do
          :session -> :trace.info(session, mfa, :call_count)
          :legacy -> :erlang.trace_info(mfa, :call_count)
        end

      case res do
        {:call_count, n} when is_integer(n) -> {mfa, n}
        _ -> {mfa, nil}
      end
    end)
  end

  @doc "Stops call counting."
  def stop_tracking(%{backend: :session, session: session}) do
    :trace.session_destroy(session)
    :ok
  catch
    _, _ -> :ok
  end

  def stop_tracking(%{backend: :legacy, mfas: mfas} = tracker) do
    for mfa <- mfas, do: :erlang.trace_pattern(mfa, false, [:local, :call_count])
    if tracker[:janitor], do: release_janitor(tracker.janitor)
    :ok
  end

  # wait for the janitor to exit, so the exclusive lock is free as soon as
  # stop_tracking/1 returns (a capture started right after must not be
  # refused)
  defp release_janitor(janitor) do
    ref = Process.monitor(janitor)
    send(janitor, :done)

    receive do
      {:DOWN, ^ref, :process, _, _} -> :ok
    after
      5_000 -> Process.demonitor(ref, [:flush])
    end
  end
end
